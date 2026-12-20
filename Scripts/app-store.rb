require "base64"
require "digest"
require "fileutils"
require "json"
require "net/http"
require "open3"
require "openssl"
require "tmpdir"
require "uri"

Dir.chdir(File.expand_path("..", __dir__))
BUNDLE_ID = "com.marcomeisen.Anchor"
PLATFORMS = { "iOS" => "IOS", "macOS" => "MAC_OS" }.freeze
DISPLAYS = {
  "iphone" => [[1206, 2622], [2622, 1206]],
  "iphone-large" => [[1320, 2868], [2868, 1320]],
  "ipad" => [[2064, 2752], [2752, 2064]],
  "mac" => [[1280, 800], [1440, 900], [2560, 1600], [2880, 1800]]
}.freeze
LOCALES = { "de-DE" => "de", "en-US" => "en" }.freeze
PLACEHOLDER = /\[(?:Vor- und Nachname|Straße Hausnummer, PLZ Ort, Land|Kontakt-E-Mail)\]/

def command(*args)
  output, error, status = Open3.capture3(*args)
  raise "#{args.first}: #{error.strip}" unless status.success?
  output.strip
end

def localized_metadata(version = nil)
  markdown = File.read("AppStore/Metadaten.md")
  german, english = markdown.split(/^### Englisch .*$/, 2)
  support = markdown[/^\| Support-URL \| (https?:\/\/\S+) \|$/, 1] or raise "Support-URL fehlt in Metadaten.md."
  privacy = markdown[/^\| Datenschutz-URL \| (https:\/\/\S+) \|$/, 1] or raise "Datenschutz-URL fehlt in Metadaten.md."
  copyright = markdown[/^\| Copyright \| `([^`]+)` \|$/, 1] or raise "Copyright fehlt in Metadaten.md."
  entries = {
    "de-DE" => [german, "Werbetext", "Beschreibung", "Schlüsselwörter", "Notizen für die Prüfung auf Deutsch"],
    "en-US" => [english, "Promotional text", "Description", "Keywords", "Review notes in English"]
  }
  texts = entries.transform_values do |section, promo, description, keywords, notes|
    {
      "promotionalText" => metadata_field(section, promo, 170),
      "description" => metadata_field(section, description, 4000),
      "keywords" => metadata_field(section, keywords, 100, bytes: true),
      "supportUrl" => support,
      "reviewNotes" => metadata_field(markdown, notes, 4000)
    }
  end
  if version
    texts.each do |locale, fields|
      path = "AppStore/Updates/#{version}.#{locale}.txt"
      raise "Versionshinweise fehlen: #{path}." unless File.file?(path)
      value = File.read(path).strip
      raise "#{path}: erwartet 1 bis 4000 Zeichen." unless value.length.between?(1, 4000)
      fields["whatsNew"] = value
    end
  end
  review_notes = texts.values.map { |fields| fields.fetch("reviewNotes") }.join("\n\n---\n\n")
  raise "Review-Notizen überschreiten zusammen 4000 UTF-8-Bytes." if review_notes.bytesize > 4000
  [texts, privacy, copyright]
end

def metadata_field(section, name, limit, bytes: false)
  heading = /^\*\*#{Regexp.escape(name)}(?: \([^\n]*\))?(?:\*\*\s*\n\n```\n(.+?)\n```|:\*\* `([^`]+)`)/m
  match = section.match(heading)
  value = match && (match[1] || match[2])
  length = value && (bytes ? value.bytesize : value.length)
  unit = bytes ? "UTF-8-Bytes" : "Zeichen"
  raise "Metadatenfeld #{name} fehlt oder überschreitet #{limit} #{unit}." unless length && length.between?(1, limit)
  value
end

def screenshot_root
  File.expand_path(ENV.fetch("ANCHORIT_SCREENSHOTS_PATH") do
    File.join(ENV.fetch("ANCHORIT_RELEASE_OUTPUT", "build/release"), "Screenshots")
  end)
end

def screenshot_paths(locale, device)
  Dir.glob(File.join(screenshot_root, locale, "#{device}-[0-9]*.{jpg,jpeg,png}")).sort
end

def source_fingerprint
  paths = command("git", "ls-files", "--cached", "--others", "--exclude-standard", "-z", "--",
                  "Anchor", "Anchor.xcodeproj", "Scripts/store-screenshots.sh",
                  "Scripts/frame-screenshots.swift").split("\0").uniq.sort
  digest = Digest::SHA256.new
  paths.select { |path| File.file?(path) }.each do |path|
    digest.update("#{path}\0#{Digest::SHA256.file(path).hexdigest}\n")
  end
  digest.hexdigest
end

def screenshot_devices(platform)
  platform == "IOS" ? %w[iphone iphone-large ipad] : %w[mac]
end

def verify_screenshot_manifests(version, platforms = PLATFORMS.values)
  fingerprint = source_fingerprint
  platforms.each do |platform|
    file = File.join(screenshot_root, platform == "IOS" ? "manifest-ios.json" : "manifest-macos.json")
    raise "Aktuelle Store-Aufnahmen fehlen: #{file}. Zuerst Scripts/store-screenshots.sh all auf dem Mac ausführen." unless File.file?(file)
    manifest = JSON.parse(File.read(file))
    unless manifest["formatVersion"] == 1 && manifest["platform"] == platform &&
           manifest["version"] == version && manifest["sourceFingerprint"] == fingerprint
      raise "#{file}: Aufnahmen passen nicht zu Version #{version} und dem aktuellen Quellstand. Neu aufnehmen."
    end
    devices = screenshot_devices(platform)
    expected = LOCALES.values.flat_map do |locale|
      devices.flat_map do |device|
        paths = screenshot_paths(locale, device)
        unless paths.length.between?(1, 10)
          raise "#{locale}/#{device}: erwartet 1 bis 10 aktuelle Aufnahmen, gefunden #{paths.length}."
        end
        paths
      end
    end
    records = manifest.fetch("files")
    recorded = records.map do |record|
      path = File.expand_path(record.fetch("path"), screenshot_root)
      unless path.start_with?(screenshot_root + File::SEPARATOR) && expected.include?(path)
        raise "#{file}: unerwarteter Bildpfad #{record['path']}."
      end
      unless Digest::SHA256.file(path).hexdigest == record.fetch("sha256")
        raise "#{path}: Datei wurde seit der Aufnahme verändert. Neu aufnehmen."
      end
      path
    end
    unless recorded.uniq.length == recorded.length && recorded.sort == expected.sort && !expected.empty?
      raise "#{file}: Bildliste fehlt, enthält Duplikate oder stimmt nicht mit den Dateien überein."
    end
  end
end

def export_metadata(version, destination)
  texts, privacy, copyright = localized_metadata(version)
  FileUtils.mkdir_p(destination)
  texts.each do |locale, fields|
    directory = File.join(destination, locale)
    FileUtils.mkdir_p(directory)
    fields.each { |name, value| File.write(File.join(directory, "#{name}.txt"), value + "\n") }
  end
  combined = texts.values.map { |fields| fields.fetch("reviewNotes") }.join("\n\n---\n\n")
  File.write(File.join(destination, "review-notes.txt"), combined + "\n")
  File.write(File.join(destination, "metadata.json"), JSON.pretty_generate({
    version: version, copyright: copyright, privacyPolicyUrl: privacy,
    releaseType: "MANUAL", localizations: texts
  }) + "\n")
  puts "Store-Texte für #{version} geprüft und exportiert: #{destination}"
end

def package_store(version)
  preflight(version)
  destination = File.expand_path(File.join(ENV.fetch("ANCHORIT_RELEASE_OUTPUT", "build/release"), "Store-#{version}"))
  parent = File.dirname(destination)
  FileUtils.mkdir_p(parent)
  directory = Dir.mktmpdir("Store-#{version}-staging-", parent)
  export_metadata(version, File.join(directory, "Metadata"))
  images = File.join(directory, "Screenshots")
  FileUtils.mkdir_p(images)
  PLATFORMS.each_value do |platform|
    manifest_name = platform == "IOS" ? "manifest-ios.json" : "manifest-macos.json"
    manifest = JSON.parse(File.read(File.join(screenshot_root, manifest_name)))
    manifest.fetch("files").each do |image|
      target = File.join(images, image.fetch("path"))
      FileUtils.mkdir_p(File.dirname(target))
      FileUtils.cp(File.join(screenshot_root, image.fetch("path")), target)
    end
    FileUtils.cp(File.join(screenshot_root, manifest_name), File.join(images, manifest_name))
  end
  # Die Testhinweise gehören zur Version; ältere Begleitdokumente nur, solange es sie gibt.
  ["Metadaten.md", "Release.md", "Einreichung-#{version}.md", "TestFlight-#{version}.md", "Screenshots-1.1.md", "Codex-Release-1.1.md"].each do |file|
    source = File.join("AppStore", file)
    FileUtils.cp(source, File.join(directory, file)) if File.file?(source)
  end
  File.write(File.join(directory, "README.txt"), <<~TEXT)
    Anchorit #{version} — Store-Unterlagen

    Metadata/de-DE und Metadata/en-US: fertige Texte für die Versionslokalisierungen.
    Metadata/review-notes.txt: gemeinsame Review-Notizen.
    Screenshots/de und Screenshots/en: echte App-Aufnahmen mit Demodaten.
    Screenshots/manifest-*.json: Quellstand, App-Version, Build und Bild-Hashes.
    Screenshots-1.1.md: Reihenfolge und Sichtprüfung.

    Die automatische Prüfung umfasst Vollständigkeit, Bildformate und Quellstand.
    Die Bilder müssen vor der Übernahme in App Store Connect visuell geprüft werden.
    Native Geräteabnahme, signierte Archive, Upload und Review sind separate Schritte.
    Namen und Untertitel bei Bedarf aus Metadaten.md übernehmen; der API-Entwurf
    übernimmt Beschreibung, Werbetext, Keywords, Neuerungen und Review-Notizen.
  TEXT
  if File.exist?(destination)
    backup = Dir.mktmpdir("Store-#{version}-previous-", parent)
    FileUtils.mv(destination, File.join(backup, File.basename(destination)))
  end
  FileUtils.mv(directory, destination)
  puts "Store-Unterlagen zusammengestellt: #{destination}"
end

def http_request(uri, request, allow_http: false)
  secure = uri.is_a?(URI::HTTPS)
  raise "Nur HTTPS wird unterstützt." unless secure || (allow_http && uri.is_a?(URI::HTTP))
  Net::HTTP.start(uri.host, uri.port, use_ssl: secure, open_timeout: 15, read_timeout: 40) do |http|
    http.request(request)
  end
end

def check_public_page(url, allow_http: false)
  uri = URI(url)
  5.times do
    response = http_request(uri, Net::HTTP::Get.new(uri), allow_http: allow_http)
    if response.is_a?(Net::HTTPRedirection) && response["location"]
      uri = URI.join(uri, response["location"])
    else
      raise "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
      body = response.body.to_s.dup.force_encoding(Encoding::UTF_8).scrub
      raise "Kontaktplatzhalter ist öffentlich sichtbar" if body.match?(PLACEHOLDER)
      return
    end
  end
  raise "zu viele Weiterleitungen"
end

def preflight(version, platforms = PLATFORMS.values)
  texts, privacy, copyright = localized_metadata(version)
  verify_screenshot_manifests(version, platforms)
  errors = []
  %w[Anchor/LegalScreens.swift docs/support.html docs/datenschutz.html].each do |path|
    errors << "#{path} enthält Kontaktplatzhalter." if File.read(path).match?(PLACEHOLDER)
  end
  errors << "Metadaten.md enthält einen Copyright-Platzhalter." if copyright.match?(PLACEHOLDER)

  platforms.flat_map { |platform| screenshot_devices(platform) }.each do |device|
    sizes = DISPLAYS.fetch(device)
    LOCALES.each_value do |locale|
      paths = screenshot_paths(locale, device)
      errors << "#{locale}/#{device}: erwartet 1 bis 10 Bildschirmfotos, gefunden #{paths.length}." unless paths.length.between?(1, 10)
      paths.each do |path|
        properties = command("sips", "-g", "pixelWidth", "-g", "pixelHeight", "-g", "hasAlpha", path)
        size = %w[pixelWidth pixelHeight].map { |key| properties[/#{key}: (\d+)/, 1].to_i }
        unless sizes.include?(size) && properties.include?("hasAlpha: no")
          errors << "#{path}: #{size.join(' × ')} oder Alphakanal ungültig."
        end
      rescue RuntimeError => error
        errors << "#{path}: #{error.message}"
      end
    end
  end

  [[texts.fetch("de-DE").fetch("supportUrl"), true], [privacy, false]].each do |url, allow_http|
    check_public_page(url, allow_http: allow_http)
  rescue SocketError, IOError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, RuntimeError => error
    errors << "#{url}: #{error.message}."
  end
  unless errors.empty?
    warn errors.map { |error| "– #{error}" }.join("\n")
    exit 1
  end
  puts "Store-Metadaten #{version}, Kontaktangaben, aktuelle Bildschirmfotos und öffentliche URLs geprüft."
end

def verify_archive(platform, path, version, build)
  raise "Unbekannte Plattform #{platform}." unless PLATFORMS.key?(platform)
  app = File.join(path, "Products/Applications/Anchorit.app")
  info = File.join(app, platform == "macOS" ? "Contents/Info.plist" : "Info.plist")
  expected = {
    "CFBundleIdentifier" => BUNDLE_ID, "CFBundleShortVersionString" => version, "CFBundleVersion" => build,
    "CFBundleDisplayName" => "Anchorit", "ITSAppUsesNonExemptEncryption" => "false"
  }
  expected.each do |key, value|
    actual = command("plutil", "-extract", key, "raw", "-o", "-", info)
    raise "#{path}: #{key} ist #{actual}, erwartet #{value}." unless actual == value
  end
  command("codesign", "--verify", "--deep", "--strict", app)
  entitlements = command("codesign", "-d", "--entitlements", ":-", app)
  json, error, status = Open3.capture3("plutil", "-convert", "json", "-o", "-", "-", stdin_data: entitlements)
  raise "Entitlements nicht lesbar: #{error.strip}" unless status.success?
  values = JSON.parse(json)
  unless values["com.apple.developer.icloud-container-environment"] == "Production" &&
         Array(values["com.apple.developer.icloud-container-identifiers"]).include?("iCloud.#{BUNDLE_ID}") &&
         Array(values["com.apple.developer.icloud-services"]).include?("CloudKit")
    raise "#{path}: CloudKit-Berechtigungen für Production fehlen."
  end
  puts "#{platform}: #{version} (#{build}), Signatur und CloudKit-Berechtigungen geprüft."
end

class AppStoreConnect
  HOST = "api.appstoreconnect.apple.com"

  def initialize
    @issuer = ENV["ASC_ISSUER_ID"]
    @key_id = ENV["ASC_KEY_ID"]
    key_path = ENV["ASC_KEY_PATH"]
    unless @key_id && key_path && File.file?(key_path)
      raise "App-Store-Connect-Zugang fehlt. ASC_KEY_ID und ASC_KEY_PATH auf einen lokal gespeicherten API-Schlüssel setzen."
    end
    @key = OpenSSL::PKey.read(File.read(key_path))
    @app = list("/v1/apps", "filter[bundleId]" => BUNDLE_ID).first
    raise "App für #{BUNDLE_ID} nicht gefunden. Team und App-Berechtigung prüfen." unless @app
  end

  def token
    return @token if @valid_until && Time.now.to_i < @valid_until
    now = Time.now.to_i
    claims = { iat: now, exp: now + 900, aud: "appstoreconnect-v1" }
    @issuer.to_s.empty? ? claims[:sub] = "user" : claims[:iss] = @issuer
    unsigned = [{ alg: "ES256", kid: @key_id, typ: "JWT" }, claims].map do |item|
      Base64.urlsafe_encode64(JSON.generate(item), padding: false)
    end.join(".")
    signed = @key.dsa_sign_asn1(Digest::SHA256.digest(unsigned))
    raw = OpenSSL::ASN1.decode(signed).value.map do |integer|
      [integer.value.to_s(16).rjust(64, "0")].pack("H*")
    end.join
    @valid_until = now + 840
    @token = "#{unsigned}.#{Base64.urlsafe_encode64(raw, padding: false)}"
  end

  def request(method, path, query = {}, body = nil)
    uri = URI.join("https://#{HOST}", path)
    raise "Unerwarteter API-Host." unless uri.host == HOST && uri.is_a?(URI::HTTPS)
    uri.query = URI.encode_www_form(query) unless query.empty?
    message = Net::HTTP.const_get(method.capitalize).new(uri)
    message["Authorization"] = "Bearer #{token}"
    message["Accept"] = "application/json"
    if body
      message["Content-Type"] = "application/json"
      message.body = JSON.generate(body)
    end
    response = http_request(uri, message)
    data = response.body.to_s.empty? ? {} : JSON.parse(response.body)
    unless response.is_a?(Net::HTTPSuccess)
      details = Array(data["errors"]).map { |error| [error["code"], error["detail"]].compact.join(" – ") }
      raise "App Store Connect #{method} #{uri.path}: HTTP #{response.code} #{details.join('; ')}"
    end
    data
  end

  def list(path, query = {})
    results = []
    while path
      page = request("GET", path, query)
      results.concat(page.fetch("data"))
      path = page.dig("links", "next")
      query = {}
    end
    results
  end

  def app_id
    @app.fetch("id")
  end

  def builds(platform, version = nil, build = nil)
    filters = { "filter[app]" => app_id, "filter[preReleaseVersion.platform]" => platform, "limit" => "200" }
    filters["filter[preReleaseVersion.version]"] = version if version
    filters["filter[version]"] = build if build
    list("/v1/builds", filters)
  end

  def versions(platform, version = nil)
    filters = { "filter[platform]" => platform }
    filters["filter[versionString]"] = version if version
    list("/v1/apps/#{app_id}/appStoreVersions", filters)
  end

  def highest_build(platform, version = nil)
    uploaded = (@uploads ||= list("/v1/apps/#{app_id}/buildUploads", "limit" => "200")).select do |item|
      attributes = item.fetch("attributes")
      attributes["platform"] == platform && (!version || attributes["cfBundleShortVersionString"] == version)
    end
    numbers = uploaded.map { |item| item.dig("attributes", "cfBundleVersion") }
    numbers.concat(builds(platform, version).map { |item| item.dig("attributes", "version") })
    numbers.compact.max_by { |number| number.split(".").map(&:to_i) }
  end

  def relation(item)
    item.slice("type", "id")
  end

  def patch(item, attributes, relationships = {})
    data = relation(item).merge("attributes" => attributes)
    data["relationships"] = relationships unless relationships.empty?
    request("PATCH", "/v1/#{item.fetch('type')}/#{item.fetch('id')}", {}, { "data" => data })
  end

  def create(type, attributes, relationships)
    data = { "type" => type, "relationships" => relationships }
    data["attributes"] = attributes unless attributes.empty?
    request("POST", "/v1/#{type}", {}, { "data" => data }).fetch("data")
  end

  def draft(platform, version, build)
    texts, privacy, copyright = localized_metadata(version)
    review_notes = texts.values.map { |fields| fields.fetch("reviewNotes") }.join("\n\n---\n\n")
    build_resource = builds(platform, version, build).find do |item|
      attributes = item.fetch("attributes")
      attributes["processingState"] == "VALID" && !attributes["expired"] &&
        attributes["buildAudienceType"] != "INTERNAL_ONLY"
    end
    raise "Kein verwendbarer Build #{version} (#{build}) für #{platform}." unless build_resource

    raise "Für den App-Store-Entwurf fehlt der verbindliche Copyright-Name." if copyright.match?(PLACEHOLDER)
    check_public_page(texts.fetch("de-DE").fetch("supportUrl"), allow_http: true)
    check_public_page(privacy)
    current = versions(platform, version).first
    if current && !%w[PREPARE_FOR_SUBMISSION DEVELOPER_REJECTED REJECTED METADATA_REJECTED].include?(version_state(current))
      raise "#{platform} #{version}: #{version_state(current)}. Nur einen bearbeitbaren Entwurf ändern."
    end
    attributes = { "releaseType" => "MANUAL", "copyright" => copyright }
    if current
      patch(current, attributes)
    else
      current = create("appStoreVersions", attributes.merge("platform" => platform, "versionString" => version),
                       { "app" => { "data" => { "type" => "apps", "id" => app_id } } })
    end
    id = current.fetch("id")
    request("PATCH", "/v1/appStoreVersions/#{id}/relationships/build", {}, { "data" => relation(build_resource) })

    localizations = list("/v1/appStoreVersions/#{id}/appStoreVersionLocalizations")
    texts.each do |locale, fields|
      fields = fields.reject { |field, _| field == "reviewNotes" }
      existing = localizations.find { |item| item.dig("attributes", "locale") == locale }
      if existing
        patch(existing, fields)
      else
        create("appStoreVersionLocalizations", fields.merge("locale" => locale),
               { "appStoreVersion" => { "data" => relation(current) } })
      end
    end
    update_privacy_url(privacy)
    details = list_review_detail(id)
    notes = { "demoAccountRequired" => false, "notes" => review_notes }
    if details
      patch(details, notes)
    else
      create("appStoreReviewDetails", notes, { "appStoreVersion" => { "data" => relation(current) } })
    end
    puts "#{platform} #{version} (#{build}) als Entwurf vorbereitet."
  end

  def update_privacy_url(privacy)
    infos = list("/v1/apps/#{app_id}/appInfos")
    editable = infos.find do |item|
      %w[PREPARE_FOR_SUBMISSION DEVELOPER_REJECTED REJECTED METADATA_REJECTED].include?(item.dig("attributes", "appStoreState") || item.dig("attributes", "state"))
    end
    return unless editable
    path = "/v1/appInfos/#{editable.fetch('id')}/appInfoLocalizations"
    list(path).each do |item|
      next unless LOCALES.key?(item.dig("attributes", "locale"))
      next if item.dig("attributes", "privacyPolicyUrl") == privacy
      patch(item, { "privacyPolicyUrl" => privacy })
    end
  end

  def list_review_detail(id)
    request("GET", "/v1/appStoreVersions/#{id}/appStoreReviewDetail").fetch("data")
  rescue RuntimeError => error
    raise unless error.message.include?("HTTP 404")
    nil
  end

  def submit(platform, version, build)
    current = versions(platform, version).first or raise "Der Versionsentwurf fehlt."
    id = current.fetch("id")
    selected = request("GET", "/v1/appStoreVersions/#{id}/build").fetch("data")
    unless selected.dig("attributes", "version") == build && selected.dig("attributes", "processingState") == "VALID"
      raise "Der geprüfte Build #{build} ist dem Entwurf noch nicht zugeordnet."
    end
    raise "Der Entwurf muss manuelle Veröffentlichung verwenden." unless current.dig("attributes", "releaseType") == "MANUAL"
    state = version_state(current)
    if %w[WAITING_FOR_REVIEW IN_REVIEW PENDING_DEVELOPER_RELEASE READY_FOR_DISTRIBUTION READY_FOR_SALE].include?(state)
      puts "#{platform} #{version}: #{state}."
      return
    end
    drafts = list("/v1/apps/#{app_id}/reviewSubmissions", "filter[platform]" => platform, "filter[state]" => "READY_FOR_REVIEW")
    submission = drafts.find { |item| item.dig("relationships", "appStoreVersionForReview", "data", "id") == id }
    if submission
      items = list("/v1/reviewSubmissions/#{submission.fetch('id')}/items", "include" => "appStoreVersion")
      unless items.one? && items.first.dig("relationships", "appStoreVersion", "data", "id") == id
        raise "Die vorhandene Einreichung enthält weitere Posten. Bitte in App Store Connect prüfen."
      end
    else
      submission = create("reviewSubmissions", { "platform" => platform },
                          { "app" => { "data" => { "type" => "apps", "id" => app_id } } })
      create("reviewSubmissionItems", {}, {
        "reviewSubmission" => { "data" => relation(submission) }, "appStoreVersion" => { "data" => relation(current) }
      })
    end
    result = patch(submission, { "submitted" => true })
    puts "#{platform} #{version} (#{build}): #{result.dig('data', 'attributes', 'state') || 'eingereicht'}."
  end

  def publish(platform, version)
    current = versions(platform, version).first or raise "Die App-Store-Version fehlt."
    state = version_state(current)
    unless state == "PENDING_DEVELOPER_RELEASE"
      raise "#{platform} #{version}: #{state}. Apple muss die Version zuerst freigeben."
    end
    create("appStoreVersionReleaseRequests", {}, { "appStoreVersion" => { "data" => relation(current) } })
    puts "Veröffentlichung für #{platform} #{version} bei Apple ausgelöst."
  end

  def version_state(item)
    attributes = item.fetch("attributes")
    attributes["appVersionState"] || attributes["appStoreState"]
  end

  def media(platform, version, replace: false)
    current = versions(platform, version).first or raise "Der Versionsentwurf fehlt."
    ensure_media_editable(current)
    localizations = list("/v1/appStoreVersions/#{current.fetch('id')}/appStoreVersionLocalizations")
    missing = LOCALES.keys - localizations.map { |locale| locale.dig("attributes", "locale") }
    raise "Im Versionsentwurf fehlen Lokalisierungen: #{missing.join(', ')}. Zuerst draft ausführen." unless missing.empty?
    library = request("GET", "/v1/apps/#{app_id}/assetLibrary").fetch("data")
    catalog = list("/v1/appAssetLibraryRefData", "filter[features]" => "APP_STORE_VERSIONS").first.fetch("attributes")
    feature = catalog.fetch("features").find { |entry| entry["featureId"] == "APP_STORE_VERSIONS" }
    policy = feature.fetch("placementPolicies").find { |entry| entry["placementType"] == "APP_SCREENSHOT" }
    devices = platform == "IOS" ? %w[iphone iphone-large ipad] : %w[mac]
    plans = []
    localizations.each do |locale|
      language = LOCALES[locale.dig("attributes", "locale")]
      next unless language
      devices.each do |device|
        paths = screenshot_paths(language, device)
        group, limit = screenshot_group(catalog, policy, device)
        unless paths.length.between?(1, limit)
          raise "#{language}/#{device}: erwartet 1 bis #{limit} Bildschirmfotos, gefunden #{paths.length}."
        end
        if plans.any? { |plan| plan[:locale].fetch("id") == locale.fetch("id") && plan[:group] == group }
          raise "Mehrere Gerätegrößen verwenden #{group}. ASC_*_SCREENSHOT_GROUP prüfen."
        end
        plans << { locale: locale, group: group, limit: limit, paths: paths }
      end
    end

    # Alle neuen Bilder der Plattform müssen bereitstehen, bevor bestehende
    # Platzierungen verändert werden. Ein fehlgeschlagener Upload lässt sie intakt.
    plans.each do |plan|
      plan[:images] = plan[:paths].map { |path| image_asset(library, path) }
      validate_media_images(plan[:images], plan[:limit], plan[:group])
      existing = screenshot_placements(plan[:locale], plan[:group])
      media_replacement(existing, plan[:images], plan[:group], replace: replace)
    end
    refreshed = versions(platform, version).find { |item| item.fetch("id") == current.fetch("id") }
    raise "Der Versionsentwurf wurde während des Uploads geändert." unless refreshed
    ensure_media_editable(refreshed)
    plans.each do |plan|
      place_images(plan[:locale], library, plan[:group], plan[:limit], plan[:paths],
                   replace: replace, images: plan[:images])
    end
  end

  def ensure_media_editable(version)
    state = version_state(version)
    unless %w[PREPARE_FOR_SUBMISSION DEVELOPER_REJECTED REJECTED METADATA_REJECTED].include?(state)
      raise "Bildschirmfotos dürfen nur in einem bearbeitbaren Versionsentwurf geändert werden (aktuell: #{state})."
    end
  end

  def screenshot_group(catalog, policy, device)
    preferred = {
      "iphone" => "IPHONE_DYNAMIC_ISLAND_MEDIUM_PROFILE",
      "iphone-large" => "IPHONE_DYNAMIC_ISLAND_LARGE_PROFILE",
      "ipad" => nil,
      "mac" => "MAC_PROFILE"
    }.fetch(device)
    display_ids = catalog.fetch("displayClasses").select do |display|
      display["deviceFamily"] == "IPAD" && (Array(display["screenDimensions"]) & %w[12.9 13 13.0]).any?
    end.map { |display| display.fetch("displayClassId") }
    allowed = policy.fetch("groupLimits").flat_map { |limit| limit.fetch("groupIds") }
    matches = catalog.fetch("placementProfileGroups").select do |group|
      id = group.fetch("placementProfileGroupId")
      allowed.include?(id) && (preferred ? id == preferred : display_ids.include?(group["displayClassId"]) && id.start_with?("IPAD"))
    end
    override = ENV["ASC_#{device.tr('-', '_').upcase}_SCREENSHOT_GROUP"]
    group = override || (matches.one? && matches.first.fetch("placementProfileGroupId"))
    known = catalog.fetch("placementProfileGroups").map { |entry| entry.fetch("placementProfileGroupId") }
    unless allowed.include?(group) && known.include?(group)
      raise "Keine gültige, eindeutige Screenshot-Gruppe für #{device}: #{matches.map { |item| item['placementProfileGroupId'] }.join(', ')}."
    end
    limit = policy.fetch("groupLimits").find { |entry| entry.fetch("groupIds").include?(group) }.fetch("maxCount")
    [group, limit]
  end

  def screenshot_placements(locale, group)
    query = {
      "filter[placementType]" => "APP_SCREENSHOT", "filter[placementGroup]" => group,
      "sort" => "placementGroupPosition", "include" => "image"
    }
    list("/v1/appStoreVersionLocalizations/#{locale.fetch('id')}/placements", query).tap do |entries|
      entries.each do |entry|
        target = entry.dig("relationships", "appStoreVersionLocalization", "data", "id")
        unless entry.dig("attributes", "placementType") == "APP_SCREENSHOT" &&
               entry.dig("attributes", "placementGroup") == group &&
               (target.nil? || target == locale.fetch("id")) &&
               entry.dig("relationships", "image", "data", "id")
          raise "Apple lieferte eine unerwartete Platzierung für #{locale.fetch('id')}/#{group}; keine Änderung."
        end
      end
    end
  end

  def validate_media_images(images, limit, group)
    unless images.length.between?(1, limit) && images.map { |image| image.fetch("id") }.uniq.length == images.length
      raise "#{group}: erwartet 1 bis #{limit} unterschiedliche Bildschirmfotos."
    end
    images.each do |image|
      attributes = image.fetch("attributes")
      ready_states = %w[PREPARE_FOR_SUBMISSION READY_FOR_REVIEW WAITING_FOR_REVIEW IN_REVIEW ACCEPTED APPROVED]
      unless attributes["specId"] && attributes["imageAsset"] &&
             ready_states.include?(attributes["state"])
        raise "#{group}: Ein neues Bild ist noch nicht zur Platzierung bereit (#{attributes['state']})."
      end
    end
  end

  def media_replacement(existing, images, group, replace:)
    wanted = images.map { |image| image.fetch("id") }
    retained = {}
    obsolete = existing.reject do |placement|
      image_id = placement.dig("relationships", "image", "data", "id")
      next false unless wanted.include?(image_id) && !retained.key?(image_id)
      retained[image_id] = placement
    end
    if !replace && !obsolete.empty?
      raise "#{group}: Vorhandene Bildschirmfotos würden mit dem neuen Satz vermischt. Für den geprüften Austausch media mit --replace ausführen."
    end
    [retained, obsolete]
  end

  def place_images(locale, library, group, limit, paths, replace: false, images: nil)
    images ||= paths.map { |path| image_asset(library, path) }
    validate_media_images(images, limit, group)
    existing = screenshot_placements(locale, group)
    retained, obsolete = media_replacement(existing, images, group, replace: replace)
    # Nur die zuvor über diesen Versionsentwurf, Sprache und Gruppe gelesenen
    # Platzierungen entfernen. Die Assets und ihre anderen Verwendungen bleiben.
    obsolete.each { |placement| request("DELETE", "/v1/appAssetLibraryPlacements/#{placement.fetch('id')}") }
    ordered = images.map do |image|
      retained[image.fetch("id")] || create("appAssetLibraryPlacements",
        { "placementType" => "APP_SCREENSHOT", "placementGroup" => group },
        { "image" => { "data" => relation(image) }, "appStoreVersionLocalization" => { "data" => relation(locale) } })
    end
    unless existing.map { |item| item.fetch("id") } == ordered.map { |item| item.fetch("id") }
      create("appAssetLibraryPlacementOrderingRequests", { "placementGroup" => group }, {
        "orderedPlacements" => { "data" => ordered.map { |item| relation(item) } },
        "appStoreVersionLocalization" => { "data" => relation(locale) }
      })
    end
    actual = screenshot_placements(locale, group).map { |item| item.dig("relationships", "image", "data", "id") }
    unless actual == images.map { |image| image.fetch("id") }
      raise "#{group}: Apple hat die gewünschte Bildreihenfolge noch nicht bestätigt. Denselben media-Befehl erneut ausführen."
    end
    puts "#{locale.dig('attributes', 'locale')}: #{images.length} aktuelle Aufnahmen für #{group} in geprüfter Reihenfolge zugeordnet."
  end

  def image_asset(library, path)
    reference = "Anchorit #{Digest::SHA256.file(path).hexdigest}"
    matches = list("/v1/appAssetLibraries/#{library.fetch('id')}/images", "filter[referenceName]" => reference)
    entry = matches.find { |item| item.dig("attributes", "state") != "FAILED" }
    entry ||= create("appAssetLibraryImages", {
      "fileName" => File.basename(path), "fileSize" => File.size(path),
      "category" => "APP_SCREENSHOTS_AND_PREVIEWS", "referenceName" => reference
    }, { "assetLibrary" => { "data" => relation(library) } })
    if entry.dig("attributes", "state") == "AWAITING_UPLOAD"
      File.open(path, "rb") do |file|
        entry.fetch("attributes").fetch("uploadOperations").each do |part|
          uri = URI(part.fetch("url"))
          upload = Net::HTTP.const_get(part.fetch("method").capitalize).new(uri)
          part.fetch("requestHeaders").each { |header| upload[header.fetch("name")] = header.fetch("value") }
          file.seek(part.fetch("offset"))
          upload.body = file.read(part.fetch("length"))
          raise "Bildtransfer fehlgeschlagen für #{path}." unless http_request(uri, upload).is_a?(Net::HTTPSuccess)
        end
      end
      patch(entry, { "uploaded" => true })
    end
    10.times do
      entry = request("GET", "/v1/appAssetLibraryImages/#{entry.fetch('id')}").fetch("data")
      state = entry.dig("attributes", "state")
      return entry if entry.dig("attributes", "specId") && entry.dig("attributes", "imageAsset")
      raise "Apple konnte #{path} nicht verarbeiten." if state == "FAILED"
      sleep 3
    end
    raise "Apple verarbeitet #{path} noch. Den selben Befehl erneut ausführen."
  end
end

def parse_version_build(version, build)
  unless version&.match?(/\A\d+\.\d+(?:\.\d+)?\z/) && build&.match?(/\A[1-9]\d*\z/)
    raise "Version und positive ganzzahlige Buildnummer angeben."
  end
end

if __FILE__ == $PROGRAM_NAME
begin
  action, *args = ARGV
  case action
  when "fingerprint"
    puts source_fingerprint
  when "preflight"
    version = args.first || "1.1"
    parse_version_build(version, "1")
    preflight(version)
  when "metadata"
    version = args.first || "1.1"
    parse_version_build(version, "1")
    destination = args[1] || File.join(ENV.fetch("ANCHORIT_RELEASE_OUTPUT", "build/release"), "Store-#{version}", "Metadata")
    export_metadata(version, destination)
  when "package"
    version = args.first || "1.1"
    parse_version_build(version, "1")
    package_store(version)
  when "archive"
    raise "archive <iOS|macOS> <Pfad> <Version> <Build>" unless args.length == 4
    verify_archive(*args)
  when "status", "upload-check", "uploaded", "draft", "media", "submit", "publish"
    if %w[uploaded draft submit].include?(action)
      platform, version, build = args
      api_platform = PLATFORMS.fetch(platform)
      parse_version_build(version, build)
    elsif action == "upload-check"
      version, build = args
      parse_version_build(version, build)
    elsif %w[media publish].include?(action)
      platform, version, option = args
      if action == "media"
        raise "media <iOS|macOS> <Version> [--replace]" unless args.length.between?(2, 3) && [nil, "--replace"].include?(option)
      elsif args.length != 2
        raise "publish <iOS|macOS> <Version>"
      end
      api_platform = PLATFORMS.fetch(platform)
      parse_version_build(version, "1")
    end
    preflight(version, [api_platform]) if %w[media submit].include?(action)
    api = AppStoreConnect.new
    case action
    when "status"
      PLATFORMS.each do |label, value|
        versions = api.versions(value).map do |item|
          attributes = item.fetch("attributes")
          "#{attributes['versionString']} (#{attributes['appVersionState'] || attributes['appStoreState']})"
        end
        highest = api.highest_build(value, args.first)
        puts "#{label}: #{versions.join(', ')}. Höchster Build#{args.first ? " für #{args.first}" : ""}: #{highest || 'keiner'}."
      end
    when "upload-check"
      PLATFORMS.each do |label, value|
        scope = label == "iOS" ? version : nil
        existing = api.builds(value, version, build)
        next unless existing.empty?
        newest = api.highest_build(value, scope)
        if newest && (build.split(".").map(&:to_i) <=> newest.split(".").map(&:to_i)) <= 0
          raise "#{label}: Build #{build} muss höher sein als #{newest}."
        end
      end
    when "uploaded"
      existing = api.builds(api_platform, version, build)
      exit 3 if existing.empty?
      states = existing.map { |item| item.dig("attributes", "processingState") }
      raise "#{platform} #{version} (#{build}): Apple meldet #{states.join(', ')}. Neue Buildnummer wählen." unless states.any? { |state| %w[PROCESSING VALID].include?(state) }
    when "draft"
      api.draft(api_platform, version, build)
    when "media"
      api.media(api_platform, version, replace: option == "--replace")
    when "submit"
      api.submit(api_platform, version, build)
    when "publish"
      api.publish(api_platform, version)
    end
  else
    abort "Aufruf: ruby Scripts/app-store.rb metadata|package|preflight|status|draft|media|submit|publish"
  end
rescue StandardError => error
  abort error.message
end
end
