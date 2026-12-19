# Run inside simple_live_app/ios after Flutter has configured the debug target.
require 'xcodeproj'

# Xcode 27 rejects older targets even for Pods' privacy resource bundles.
# Match Runner's minimum in this generated simulator project only.
pods = Xcodeproj::Project.open('Pods/Pods.xcodeproj')
pods.targets.each do |target|
  target.build_configurations.each do |config|
    minimum = config.build_settings['IPHONEOS_DEPLOYMENT_TARGET']
    if minimum && minimum.to_f < 15
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
    end
  end
end
pods.save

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
    'PRODUCT_NAME' => '$(TARGET_NAME)',
    'IPHONEOS_DEPLOYMENT_TARGET' => '27.1',
    'PRODUCT_BUNDLE_IDENTIFIER' => 'com.simplelive.app.DuoUITests',
    'TEST_TARGET_NAME' => 'Runner',
    'TARGETED_DEVICE_FAMILY' => '1',
    'SUPPORTED_PLATFORMS' => 'iphonesimulator'
  )
end
project.save
# Flutter adds a build pre-action to stage Flutter.framework for SwiftPM.
# Keep it and the Debug launch settings when adding the UI tests.
scheme = Xcodeproj::XCScheme.new('Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme')
scheme.add_test_target(tests)
scheme.add_build_target(tests, false)
scheme.save_as(project.path, 'DuoUITests', true)
