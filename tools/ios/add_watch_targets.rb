# Adds the Apple Watch app (SteadyWatch) and its complications
# (SteadyWatchWidgets) to app/ios/Runner.xcodeproj: the watch app is
# embedded in Runner under Watch/, the complications in the watch app's
# PlugIns. Both share the widgets' snapshot code (SteadyWidgets/Glance*.swift,
# SharedGlanceStore.swift). Also adds Runner/WatchGlance.swift, which sends
# the snapshot to the watch. Run once (it refuses to add the targets twice):
#   gem install xcodeproj && ruby tools/ios/add_watch_targets.rb
# Kept for the record and for rebuilding the targets if the project is
# regenerated.
require "xcodeproj"

WATCHOS = "10.0"
BASE_ID = "io.github.aliaksandrkazarez.steady"

root = File.expand_path("../../app/ios", __dir__)
project = Xcodeproj::Project.open(File.join(root, "Runner.xcodeproj"))
abort "SteadyWatch already exists" if project.targets.any? { |t| t.name == "SteadyWatch" }

runner = project.targets.find { |t| t.name == "Runner" }
groups = project.main_group.children.select { |g| g.respond_to?(:path) }
widgets_group = groups.find { |g| g.path == "SteadyWidgets" } || abort("SteadyWidgets group missing")
runner_group = groups.find { |g| g.path == "Runner" } || abort("Runner group missing")

def file_in(group, name)
  group.files.find { |f| f.path == name } || group.new_file(name)
end

shared = %w[GlanceModel.swift GlanceViews.swift SharedGlanceStore.swift].map { |n| file_in(widgets_group, n) }

watch = project.new_target(:application, "SteadyWatch", :watchos, WATCHOS, nil, :swift)
complications = project.new_target(:app_extension, "SteadyWatchWidgets", :watchos, WATCHOS, nil, :swift)

watch_group = project.main_group.new_group("SteadyWatch", "SteadyWatch")
%w[SteadyWatchApp.swift WatchPages.swift WatchGlanceStore.swift].each do |name|
  watch.source_build_phase.add_file_reference(watch_group.new_file(name))
end
watch.resources_build_phase.add_file_reference(watch_group.new_file("Assets.xcassets"))
watch_group.new_file("Info.plist")
watch_group.new_file("SteadyWatch.entitlements")

complications_group = project.main_group.new_group("SteadyWatchWidgets", "SteadyWatchWidgets")
%w[SteadyWatchWidgets.swift WatchComplicationViews.swift].each do |name|
  complications.source_build_phase.add_file_reference(complications_group.new_file(name))
end
complications_group.new_file("Info.plist")
complications_group.new_file("SteadyWatchWidgets.entitlements")

[watch, complications].each do |t|
  shared.each { |ref| t.source_build_phase.add_file_reference(ref) }
end

# Same Flutter xcconfigs as Runner, so FLUTTER_BUILD_NAME and
# FLUTTER_BUILD_NUMBER (the version and build in Info.plist) and the
# signing team match the app.
{ watch => [BASE_ID + ".watchkitapp", "SteadyWatch"],
  complications => [BASE_ID + ".watchkitapp.widgets", "SteadyWatchWidgets"] }.each do |target, (id, dir)|
  target.build_configurations.each do |config|
    base = runner.build_configurations.find { |c| c.name == config.name }
    config.base_configuration_reference = base.base_configuration_reference
    s = config.build_settings
    s["PRODUCT_BUNDLE_IDENTIFIER"] = id
    s["PRODUCT_NAME"] = "$(TARGET_NAME)"
    s["INFOPLIST_FILE"] = "#{dir}/Info.plist"
    s["GENERATE_INFOPLIST_FILE"] = "NO"
    s["CODE_SIGN_ENTITLEMENTS"] = "#{dir}/#{dir}.entitlements"
    s["CODE_SIGN_STYLE"] = "Automatic"
    s["SDKROOT"] = "watchos"
    s["SUPPORTED_PLATFORMS"] = "watchos watchsimulator"
    s["WATCHOS_DEPLOYMENT_TARGET"] = WATCHOS
    s["TARGETED_DEVICE_FAMILY"] = "4"
    s["SWIFT_VERSION"] = "5.0"
    s["SKIP_INSTALL"] = "YES"
    s["ENABLE_BITCODE"] = "NO"
    s["SWIFT_EMIT_LOC_STRINGS"] = "YES"
    s.delete("IPHONEOS_DEPLOYMENT_TARGET")
    if target == watch
      s["ASSETCATALOG_COMPILER_APPICON_NAME"] = "AppIcon"
      s["LD_RUNPATH_SEARCH_PATHS"] = ["$(inherited)", "@executable_path/Frameworks"]
    else
      s["APPLICATION_EXTENSION_API_ONLY"] = "YES"
      s["LD_RUNPATH_SEARCH_PATHS"] = ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"]
    end
  end
end

# The complications ride in the watch app...
watch.add_dependency(complications)
embed_ext = watch.new_copy_files_build_phase("Embed Foundation Extensions")
embed_ext.symbol_dst_subfolder_spec = :plug_ins
embed_ext.dst_path = ""
embed_ext.add_file_reference(complications.product_reference).settings = { "ATTRIBUTES" => ["RemoveHeadersOnCopy"] }

# ...and the watch app in the phone app, under Watch/.
runner.add_dependency(watch)
embed_watch = project.new(Xcodeproj::Project::Object::PBXCopyFilesBuildPhase)
embed_watch.name = "Embed Watch Content"
embed_watch.symbol_dst_subfolder_spec = :products_directory
embed_watch.dst_path = "$(CONTENTS_FOLDER_PATH)/Watch"
embed_watch.add_file_reference(watch.product_reference).settings = { "ATTRIBUTES" => ["RemoveHeadersOnCopy"] }
# Before Flutter's "Thin Binary" script, or Xcode reports a build cycle.
thin = runner.build_phases.index { |p| p.respond_to?(:name) && p.name == "Thin Binary" }
runner.build_phases.insert(thin || runner.build_phases.length, embed_watch)

# The phone side of the connection.
runner.source_build_phase.add_file_reference(file_in(runner_group, "WatchGlance.swift"))

attributes = project.root_object.attributes["TargetAttributes"]
[watch, complications].each { |t| attributes[t.uuid] = { "CreatedOnToolsVersion" => "16.0" } }
project.save
puts "Added SteadyWatch (#{watch.uuid}) and SteadyWatchWidgets (#{complications.uuid})"
