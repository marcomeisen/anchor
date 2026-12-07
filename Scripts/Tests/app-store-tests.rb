#!/usr/bin/env ruby
# Netzwerkfreie Regressionstests für den Austausch von Store-Bildschirmfotos.
require_relative "../app-store"

class MediaTestAPI < AppStoreConnect
  attr_accessor :state, :state_after_upload, :fail_asset, :fail_create_once, :unexpected_placement
  attr_reader :events, :placements, :localizations, :catalog

  def initialize
    @state = "PREPARE_FOR_SUBMISSION"
    @version_reads = 0
    @events = []
    @placements = []
    @next_id = 0
    @localizations = LOCALES.keys.map.with_index do |locale, index|
      { "type" => "appStoreVersionLocalizations", "id" => "locale-#{index}", "attributes" => { "locale" => locale } }
    end
    groups = %w[IPHONE_DYNAMIC_ISLAND_MEDIUM_PROFILE IPHONE_DYNAMIC_ISLAND_LARGE_PROFILE IPAD_13_PROFILE MAC_PROFILE]
    @catalog = {
      "displayClasses" => [{ "displayClassId" => "IPAD_13", "deviceFamily" => "IPAD", "screenDimensions" => ["13"] }],
      "placementProfileGroups" => groups.map do |group|
        { "placementProfileGroupId" => group, "displayClassId" => group == "IPAD_13_PROFILE" ? "IPAD_13" : group }
      end,
      "features" => [{ "featureId" => "APP_STORE_VERSIONS", "placementPolicies" => [{
        "placementType" => "APP_SCREENSHOT", "groupLimits" => [{ "groupIds" => groups, "maxCount" => 10 }]
      }] }]
    }
  end

  def app_id
    "app"
  end

  def versions(_platform, _version = nil)
    @version_reads += 1
    current_state = @version_reads > 1 && @state_after_upload ? @state_after_upload : @state
    [{ "type" => "appStoreVersions", "id" => "version-1.1", "attributes" => { "appVersionState" => current_state } }]
  end

  def screenshot_paths(locale, device)
    ["#{locale}/#{device}-1.jpg", "#{locale}/#{device}-2.jpg"]
  end

  def image_asset(_library, path)
    @events << [:asset, path]
    raise "Upload fehlgeschlagen" if path == fail_asset
    {
      "type" => "appAssetLibraryImages", "id" => "asset-#{path}",
      "attributes" => { "state" => "PREPARE_FOR_SUBMISSION", "specId" => "spec", "imageAsset" => { "width" => 1440 } }
    }
  end

  def add_placement(locale, group, image_id, type: "APP_SCREENSHOT")
    @next_id += 1
    placement = {
      "type" => "appAssetLibraryPlacements", "id" => "placement-#{@next_id}",
      "attributes" => { "placementType" => type, "placementGroup" => group },
      "relationships" => {
        "image" => { "data" => { "type" => "appAssetLibraryImages", "id" => image_id } },
        "appStoreVersionLocalization" => { "data" => relation(locale) }
      }
    }
    @placements << placement
    placement
  end

  def list(path, query = {})
    return @localizations if path == "/v1/appStoreVersions/version-1.1/appStoreVersionLocalizations"
    return [{ "attributes" => @catalog }] if path == "/v1/appAssetLibraryRefData"
    match = path.match(%r{\A/v1/appStoreVersionLocalizations/([^/]+)/placements\z})
    raise "Unerwarteter Lesezugriff: #{path}" unless match
    selected = @placements.select do |item|
      item.dig("relationships", "appStoreVersionLocalization", "data", "id") == match[1] &&
        item.dig("attributes", "placementType") == query.fetch("filter[placementType]") &&
        item.dig("attributes", "placementGroup") == query.fetch("filter[placementGroup]")
    end
    selected += [unexpected_placement] if unexpected_placement
    selected
  end

  def request(method, path, _query = {}, _body = nil)
    return { "data" => { "type" => "appAssetLibraries", "id" => "library" } } if method == "GET" && path == "/v1/apps/app/assetLibrary"
    match = path.match(%r{\A/v1/appAssetLibraryPlacements/([^/]+)\z})
    raise "Unerwartete API-Mutation: #{method} #{path}" unless method == "DELETE" && match
    @events << [:delete, match[1]]
    @placements.reject! { |item| item.fetch("id") == match[1] }
    {}
  end

  def create(type, attributes, relationships)
    case type
    when "appAssetLibraryPlacements"
      if fail_create_once
        self.fail_create_once = false
        raise "Unterbrochene Verbindung"
      end
      locale = relationships.fetch("appStoreVersionLocalization").fetch("data")
      image_id = relationships.fetch("image").fetch("data").fetch("id")
      entry = add_placement(locale, attributes.fetch("placementGroup"), image_id)
      @events << [:create, entry.fetch("id")]
      entry
    when "appAssetLibraryPlacementOrderingRequests"
      ordered_ids = relationships.fetch("orderedPlacements").fetch("data").map { |item| item.fetch("id") }
      ordered = ordered_ids.map { |id| @placements.find { |item| item.fetch("id") == id } || raise("Unbekannte Platzierung") }
      @placements = @placements.reject { |item| ordered_ids.include?(item.fetch("id")) } + ordered
      @events << [:order, ordered_ids]
      { "type" => type, "id" => "ordering" }
    else
      raise "Unerwarteter Ressourcentyp: #{type}"
    end
  end

  def mutations
    events.select { |event| %i[delete create order].include?(event.first) }
  end
end

def assert(condition, message = "Erwartung nicht erfüllt")
  raise message unless condition
end

def assert_equal(expected, actual)
  assert(expected == actual, "Erwartet #{expected.inspect}, erhalten #{actual.inspect}")
end

def assert_raises(message)
  begin
    yield
  rescue RuntimeError => error
    assert(error.message.match?(message), "Unerwarteter Fehler: #{error.message}")
    return
  end
  raise "Erwarteter Fehler blieb aus: #{message.inspect}"
end

tests = {
  "Veröffentlichte Version bleibt unverändert" => lambda do
    api = MediaTestAPI.new
    api.state = "READY_FOR_DISTRIBUTION"
    assert_raises(/bearbeitbaren Versionsentwurf/) { api.media("MAC_OS", "1.1", replace: true) }
    assert_equal([], api.events)
  end,
  "Alte und neue Bilder werden ohne --replace nicht vermischt" => lambda do
    api = MediaTestAPI.new
    original = api.add_placement(api.localizations.first, "MAC_PROFILE", "old")
    assert_raises(/--replace/) { api.media("MAC_OS", "1.1") }
    assert_equal([original], api.placements)
    assert_equal([], api.mutations)
  end,
  "Ein später fehlgeschlagener Upload lässt alle Platzierungen intakt" => lambda do
    api = MediaTestAPI.new
    originals = api.localizations.map { |locale| api.add_placement(locale, "MAC_PROFILE", "old-#{locale['id']}") }
    api.fail_asset = "en/mac-2.jpg"
    assert_raises(/Upload fehlgeschlagen/) { api.media("MAC_OS", "1.1", replace: true) }
    assert_equal(originals, api.placements)
    assert_equal([], api.mutations)
  end,
  "Austausch erfasst nur die gewählten Screenshot-Platzierungen" => lambda do
    api = MediaTestAPI.new
    de = api.localizations.first
    old = api.add_placement(de, "MAC_PROFILE", "old")
    protected = [
      api.add_placement({ "type" => de["type"], "id" => "locale-of-version-1.0" }, "MAC_PROFILE", "old-version"),
      api.add_placement({ "type" => de["type"], "id" => "fr-locale" }, "MAC_PROFILE", "other-language"),
      api.add_placement(de, "IPHONE_DYNAMIC_ISLAND_LARGE_PROFILE", "other-device"),
      api.add_placement(de, "MAC_PROFILE", "preview", type: "APP_PREVIEW")
    ]
    api.media("MAC_OS", "1.1", replace: true)
    assert_equal([old.fetch("id")], api.events.select { |event| event.first == :delete }.map(&:last))
    assert(protected.all? { |placement| api.placements.include?(placement) })
    first_mutation = api.events.index { |event| %i[delete create order].include?(event.first) }
    assert_equal(4, api.events.take(first_mutation).count { |event| event.first == :asset })
  end,
  "Reihenfolge wird gesetzt und ein zweiter Lauf erzeugt keine Duplikate" => lambda do
    api = MediaTestAPI.new
    api.localizations.each do |locale|
      language = LOCALES.fetch(locale.dig("attributes", "locale"))
      api.screenshot_paths(language, "mac").reverse.each { |path| api.add_placement(locale, "MAC_PROFILE", "asset-#{path}") }
    end
    api.media("MAC_OS", "1.1")
    assert_equal([:order, :order], api.mutations.map(&:first))
    previous_mutations = api.mutations.dup
    api.media("MAC_OS", "1.1")
    assert_equal(previous_mutations, api.mutations)
    assert_equal(4, api.placements.length)
  end,
  "Abgebrochener Austausch lässt sich ohne doppelte Platzierungen fortsetzen" => lambda do
    api = MediaTestAPI.new
    api.add_placement(api.localizations.first, "MAC_PROFILE", "old")
    api.fail_create_once = true
    assert_raises(/Unterbrochene Verbindung/) { api.media("MAC_OS", "1.1", replace: true) }
    api.media("MAC_OS", "1.1", replace: true)
    assert_equal(4, api.placements.length)
    assert_equal(4, api.placements.map { |item| item.dig("relationships", "image", "data", "id") }.uniq.length)
  end,
  "Versionswechsel während des Uploads verhindert Platzierungsänderungen" => lambda do
    api = MediaTestAPI.new
    original = api.add_placement(api.localizations.first, "MAC_PROFILE", "old")
    api.state_after_upload = "WAITING_FOR_REVIEW"
    assert_raises(/bearbeitbaren Versionsentwurf/) { api.media("MAC_OS", "1.1", replace: true) }
    assert_equal([original], api.placements)
    assert_equal([], api.mutations)
  end,
  "Unerwartete Platzierung einer anderen Gruppe wird nie gelöscht" => lambda do
    api = MediaTestAPI.new
    foreign = api.add_placement(api.localizations.first, "FOREIGN_GROUP", "foreign")
    api.unexpected_placement = foreign
    assert_raises(/unerwartete Platzierung/) { api.media("MAC_OS", "1.1", replace: true) }
    assert_equal([foreign], api.placements)
    assert_equal([], api.mutations)
  end,
  "Fehlende Übersetzung verhindert unvollständigen Media-Lauf" => lambda do
    api = MediaTestAPI.new
    api.localizations.pop
    assert_raises(/Lokalisierungen/) { api.media("MAC_OS", "1.1", replace: true) }
    assert_equal([], api.events)
  end,
  "Beide iPhone-Größen bleiben getrennt und benötigen den Live-Katalog" => lambda do
    api = MediaTestAPI.new
    policy = api.catalog.fetch("features").first.fetch("placementPolicies").first
    assert_equal("IPHONE_DYNAMIC_ISLAND_MEDIUM_PROFILE", api.screenshot_group(api.catalog, policy, "iphone").first)
    assert_equal("IPHONE_DYNAMIC_ISLAND_LARGE_PROFILE", api.screenshot_group(api.catalog, policy, "iphone-large").first)
    api.catalog.fetch("placementProfileGroups").reject! { |group| group["placementProfileGroupId"] == "IPHONE_DYNAMIC_ISLAND_MEDIUM_PROFILE" }
    assert_raises(/gültige, eindeutige Screenshot-Gruppe/) { api.screenshot_group(api.catalog, policy, "iphone") }
  end,
  "Doppelte Bilder und noch verarbeitete Assets werden abgewiesen" => lambda do
    api = MediaTestAPI.new
    image = api.image_asset({}, "de/mac-1.jpg")
    assert_raises(/unterschiedliche Bildschirmfotos/) { api.validate_media_images([image, image], 10, "MAC_PROFILE") }
    image["attributes"]["state"] = "UPLOAD_COMPLETE"
    assert_raises(/noch nicht zur Platzierung bereit/) { api.validate_media_images([image], 10, "MAC_PROFILE") }
    assert_equal([], api.mutations)
  end
}

failures = []
tests.each do |name, test|
  begin
    test.call
    puts "OK: #{name}"
  rescue StandardError => error
    failures << name
    warn "FEHLER: #{name}: #{error.message}"
  end
end
abort "#{failures.length} von #{tests.length} Tests fehlgeschlagen." unless failures.empty?
puts "#{tests.length} Media-Regressionstests erfolgreich; keine Netzwerkaufrufe."
