minimum_ios_version = '15.0'
platform :ios, minimum_ios_version

target 'FinLit' do
  use_frameworks!

  pod 'Firebase/Core'
  pod 'Firebase/Firestore'
end

# Xcode can reject older minimums declared by individual podspecs.
post_install do |installer|
  minimum_deployment_target = Gem::Version.new(minimum_ios_version)

  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      deployment_target = config.build_settings['IPHONEOS_DEPLOYMENT_TARGET']
      next unless deployment_target && Gem::Version.new(deployment_target) < minimum_deployment_target

      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = minimum_ios_version
    end
  end
end
