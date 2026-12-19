# Run inside simple_live_app/ios after Flutter has configured the debug target.
require 'xcodeproj'

project = Xcodeproj::Project.open('Runner.xcodeproj')
runner = project.targets.find { |target| target.name == 'Runner' }
abort 'Runner target missing' unless runner
tests = project.new_target(:ui_test_bundle, 'DuoUITests', :ios, '27.1')
tests.add_dependency(runner)
source = project.main_group.new_file('../test_native/iphone_duo/DuoUITests.swift')
tests.source_build_phase.add_file_reference(source)
tests.build_configurations.each do |config|
  config.build_settings.merge!(
    'SWIFT_VERSION' => '5.0',
    'GENERATE_INFOPLIST_FILE' => 'YES',
    'PRODUCT_BUNDLE_IDENTIFIER' => 'com.simplelive.app.DuoUITests',
    'TEST_TARGET_NAME' => 'Runner',
    'TARGETED_DEVICE_FAMILY' => '1',
    'SUPPORTED_PLATFORMS' => 'iphonesimulator'
  )
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.configure_with_targets(runner, tests, launch_target: true)
scheme.add_build_target(tests, false)
scheme.save_as(project.path, 'DuoUITests', true)
