require "base64"
require "digest"
require "json"
require "net/http"
require "open3"
require "openssl"
require "uri"

Dir.chdir(File.expand_path("..", __dir__))
BUNDLE_ID = "com.marcomeisen.Anchor"
PLATFORMS = { "iOS" => "IOS", "macOS" => "MAC_OS" }.freeze
DISPLAYS = {
  "iphone" => [[1320, 2868], [2868, 1320]],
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

def localized_metadata
  markdown = File.read("AppStore/Metadaten.md")
  german, english = markdown.split(/^### Englisch .*$/, 2)
  support = markdown[/^\| Support-URL \| (https:\/\/\S+) \|$/, 1] or raise "Support-URL fehlt in Metadaten.md."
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
      "keywords" => metadata_field(section, keywords, 100),
      "supportUrl" => support,
      "reviewNotes" => metadata_field(markdown, notes, 4000)
    }
  end
  [texts, privacy, copyright]
end

def metadata_field(section, name, limit)
  heading = /^\*\*#{Regexp.escape(name)}(?: \([^\n]*\))?(?:\*\*\s*\n\n```\n(.+?)\n```|:\*\* `([^`]+)`)/m
  match = section.match(heading)
  value = match && (match[1] || match[2])
  raise "Metadatenfeld #{name} fehlt oder überschreitet #{limit} Zeichen." unless value && value.length.between?(1, limit)
  value
end

def screenshot_paths(locale, device)
  paths = Dir.glob("AppStore/Screenshots/#{locale}/#{device}-*.{jpg,jpeg,png}")
  paths = Dir.glob("AppStore/Screenshots/#{device}-*.{jpg,jpeg,png}") if locale == "de" && paths.empty?
  paths.sort
end

def http_request(uri, request)
  raise "Nur HTTPS wird unterstützt." unless uri.is_a?(URI::HTTPS)
  Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 15, read_timeout: 40) do |http|
    http.request(request)
  end
end

def check_public_page(url)
  uri = URI(url)
  5.times do
    response = http_request(uri, Net::HTTP::Get.new(uri))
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

def preflight
  texts, privacy, copyright = localized_metadata
  errors = []
  %w[Anchor/LegalScreens.swift docs/support.html docs/datenschutz.html].each do |path|
    errors << "#{path} enthält Kontaktplatzhalter." if File.read(path).match?(PLACEHOLDER)
  end
  errors << "Metadaten.md enthält einen Copyright-Platzhalter." if copyright.match?(PLACEHOLDER)

  DISPLAYS.each do |device, sizes|
    primary = screenshot_paths("de", device)
    errors << "#{device}: erwartet 1 bis 10 deutsche Bildschirmfotos, gefunden #{primary.length}." unless primary.length.between?(1, 10)
    LOCALES.each_value do |locale|
      paths = screenshot_paths(locale, device)
      errors << "#{locale}/#{device}: mehr als 10 Bildschirmfotos." if paths.length > 10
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

  [texts.fetch("de-DE").fetch("supportUrl"), privacy].each do |url|
    check_public_page(url)
  rescue SocketError, IOError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, RuntimeError => error
    errors << "#{url}: #{error.message}."
  end
  unless errors.empty?
    warn errors.map { |error| "– #{error}" }.join("\n")
    exit 1
  end
  puts "Store-Metadaten, Kontaktangaben, Bildschirmfotos und öffentliche URLs geprüft."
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
    build_resource = builds(platform, version, build).find do |item|
      attributes = item.fetch("attributes")
      attributes["processingState"] == "VALID" && !attributes["expired"] &&
        attributes["buildAudienceType"] != "INTERNAL_ONLY"
    end
    raise "Kein verwendbarer Build #{version} (#{build}) für #{platform}." unless build_resource

    texts, privacy, copyright = localized_metadata
    raise "Für den App-Store-Entwurf fehlt der verbindliche Copyright-Name." if copyright.match?(PLACEHOLDER)
    check_public_page(texts.fetch("de-DE").fetch("supportUrl"))
    check_public_page(privacy)
    current = versions(platform, version).first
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
      update = "AppStore/Updates/#{version}.#{locale}.txt"
      fields["whatsNew"] = File.read(update).strip if File.file?(update)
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
    review_notes = texts.values.map { |fields| fields.fetch("reviewNotes") }.join("\n\n---\n\n")
    raise "Review-Notizen überschreiten zusammen 4000 Zeichen." if review_notes.length > 4000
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

  def media(platform, version)
    current = versions(platform, version).first or raise "Der Versionsentwurf fehlt."
    localizations = list("/v1/appStoreVersions/#{current.fetch('id')}/appStoreVersionLocalizations")
    library = request("GET", "/v1/apps/#{app_id}/assetLibrary").fetch("data")
    catalog = list("/v1/appAssetLibraryRefData", "filter[features]" => "APP_STORE_VERSIONS").first.fetch("attributes")
    feature = catalog.fetch("features").find { |entry| entry["featureId"] == "APP_STORE_VERSIONS" }
    policy = feature.fetch("placementPolicies").find { |entry| entry["placementType"] == "APP_SCREENSHOT" }
    devices = platform == "IOS" ? %w[iphone ipad] : %w[mac]
    localizations.each do |locale|
      language = LOCALES[locale.dig("attributes", "locale")]
      next unless language
      devices.each do |device|
        paths = screenshot_paths(language, device)
        next if paths.empty?
        group, limit = screenshot_group(catalog, policy, device)
        place_images(locale, library, group, limit, paths)
      end
    end
  end

  def screenshot_group(catalog, policy, device)
    preferred = { "iphone" => "IPHONE_DYNAMIC_ISLAND_LARGE_PROFILE", "mac" => "MAC_PROFILE" }[device]
    display_ids = catalog.fetch("displayClasses").select do |display|
      display["deviceFamily"] == "IPAD" && (Array(display["screenDimensions"]) & %w[12.9 13 13.0]).any?
    end.map { |display| display.fetch("displayClassId") }
    allowed = policy.fetch("groupLimits").flat_map { |limit| limit.fetch("groupIds") }
    matches = catalog.fetch("placementProfileGroups").select do |group|
      id = group.fetch("placementProfileGroupId")
      allowed.include?(id) && (preferred ? id == preferred : display_ids.include?(group["displayClassId"]) && id.start_with?("IPAD"))
    end
    override = ENV["ASC_#{device.upcase}_SCREENSHOT_GROUP"]
    group = override || (matches.one? && matches.first.fetch("placementProfileGroupId"))
    raise "Keine eindeutige Screenshot-Gruppe für #{device}: #{matches.map { |item| item['placementProfileGroupId'] }.join(', ')}." unless allowed.include?(group)
    limit = policy.fetch("groupLimits").find { |entry| entry.fetch("groupIds").include?(group) }.fetch("maxCount")
    [group, limit]
  end

  def place_images(locale, library, group, limit, paths)
    query = { "filter[placementType]" => "APP_SCREENSHOT", "filter[placementGroup]" => group, "include" => "image" }
    existing = list("/v1/appStoreVersionLocalizations/#{locale.fetch('id')}/placements", query)
    images = paths.map { |path| image_asset(library, path) }.uniq { |image| image.fetch("id") }
    placed = existing.map { |item| item.dig("relationships", "image", "data", "id") }
    remaining = images.reject { |image| placed.include?(image.fetch("id")) }
    raise "#{group} hat zu wenig freie Plätze. Vorhandene Screenshots in App Store Connect prüfen." if existing.length + remaining.length > limit
    remaining.each do |image|
      create("appAssetLibraryPlacements", { "placementType" => "APP_SCREENSHOT", "placementGroup" => group },
             { "image" => { "data" => relation(image) }, "appStoreVersionLocalization" => { "data" => relation(locale) } })
    end
    puts "#{locale.dig('attributes', 'locale')}: #{paths.length} Aufnahmen für #{group} zugeordnet."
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

begin
  action, *args = ARGV
  case action
  when "preflight"
    preflight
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
      platform, version = args
      api_platform = PLATFORMS.fetch(platform)
      parse_version_build(version, "1")
    end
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
      api.media(api_platform, version)
    when "submit"
      preflight
      api.submit(api_platform, version, build)
    when "publish"
      api.publish(api_platform, version)
    end
  else
    abort "Aufruf: ruby Scripts/app-store.rb preflight|status|draft|media|submit|publish"
  end
rescue StandardError => error
  abort error.message
end
