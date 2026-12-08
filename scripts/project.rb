require 'xcodeproj'
existing = File.exist?('STLViewer.xcodeproj/project.pbxproj') ? Xcodeproj::Project.open('STLViewer.xcodeproj') : nil
build_number = existing ? existing.targets.flat_map(&:build_configurations).map { |c| c.build_settings['CURRENT_PROJECT_VERSION'].to_i }.max.to_s : '1'
marketing_version = existing&.targets&.find { |target| target.name == 'STLViewer' }&.build_configurations&.first&.build_settings&.fetch('MARKETING_VERSION', '1.0') || '1.0'
p = Xcodeproj::Project.new('STLViewer.xcodeproj')
p.root_object.development_region = 'de'
p.root_object.known_regions = %w[de Base]
app = p.new_target(:application, 'STLViewer', :ios, '17.0')
tests = p.new_target(:unit_test_bundle, 'STLViewerTests', :ios, '17.0')
tests.add_dependency(app)
%w[STLViewer STLViewerTests].zip([app,tests]).each do |dir,target|
 g=p.main_group.new_group(dir,dir)
 Dir.glob("#{dir}/*.swift").sort.each { |f| target.add_file_references([g.new_file(File.basename(f))]) }
 target.build_configurations.each do |c|
  c.build_settings.merge!('PRODUCT_BUNDLE_IDENTIFIER'=>"info.schreiber.stlviewer#{target==tests ? '.tests' : ''}", 'SWIFT_VERSION'=>'5.0', 'TARGETED_DEVICE_FAMILY'=>'1,2', 'DEVELOPMENT_TEAM'=>ENV.fetch('STLVIEWER_TEAM_ID',''), 'CODE_SIGN_STYLE'=>'Automatic', 'GENERATE_INFOPLIST_FILE'=>'YES', 'MARKETING_VERSION'=>marketing_version, 'CURRENT_PROJECT_VERSION'=>build_number)
  if target==app
   c.build_settings.merge!('INFOPLIST_FILE'=>'STLViewer/Info.plist', 'CODE_SIGN_ENTITLEMENTS'=>'STLViewer/STLViewer.entitlements', 'ASSETCATALOG_COMPILER_APPICON_NAME'=>'AppIcon', 'INFOPLIST_KEY_CFBundleDisplayName'=>'STL Viewer', 'INFOPLIST_KEY_ITSAppUsesNonExemptEncryption'=>'NO', 'INFOPLIST_KEY_UILaunchScreen_Generation'=>'YES','INFOPLIST_KEY_UIApplicationSceneManifest_Generation'=>'YES', 'SWIFT_OBJC_BRIDGING_HEADER'=>'STLViewer/Bridge.h',  'OTHER_LDFLAGS'=>'$(inherited) -lz "$(PROJECT_DIR)/Slicing/Artifacts/$(PLATFORM_NAME)/libSTLViewerBambu.a" "$(PROJECT_DIR)/build/local-network-runtime/$(PLATFORM_NAME)/libSTLViewerNetworking.a" -lc++ -liconv -framework ModelIO -framework CoreText -framework Accelerate',  'INFOPLIST_KEY_UISupportedInterfaceOrientations'=>'UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight')
  else
   c.build_settings.merge!('TEST_HOST'=>'$(BUILT_PRODUCTS_DIR)/STLViewer.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/STLViewer','BUNDLE_LOADER'=>'$(TEST_HOST)')
  end
 end
 if target==app
  target.resources_build_phase.add_file_reference(p.main_group.new_file('build/RuntimePayload'))
  %w[Assets.xcassets PrivacyInfo.xcprivacy Samples SlicingProfiles SlicingLicenses BambuDispatchRules].each {|f| target.resources_build_phase.add_file_reference(g.new_file(f))}
 end
end
fixtures=p.main_group.new_file('STLViewerTests/SlicingFixtures')
tests.resources_build_phase.add_file_reference(fixtures)
share=p.new_target(:app_extension,'STLViewerShare',:ios,'17.0')
app.add_dependency(share)
embed=app.new_copy_files_build_phase('Embed App Extensions');embed.dst_subfolder_spec='13'
embed.add_file_reference(share.product_reference).settings={'ATTRIBUTES'=>%w[RemoveHeadersOnCopy]}
g=p.main_group.new_group('STLViewerShare','STLViewerShare')
share.add_file_references([g.new_file('ShareViewController.swift')])
app.source_build_phase.files.each do |file|
 if %w[Archive.swift Model.swift GCode.swift ThreeMF.swift PaintSelector.swift SharedImport.swift ImportFileName.swift SharedFileReceiver.swift OBJReader.swift Viewport.swift].include?(file.file_ref.path)
  share.add_file_references([file.file_ref])
 end
end
share.build_configurations.each do |c|
 c.build_settings.merge!('PRODUCT_BUNDLE_IDENTIFIER'=>'info.schreiber.stlviewer.share','SWIFT_VERSION'=>'5.0','TARGETED_DEVICE_FAMILY'=>'1,2','DEVELOPMENT_TEAM'=>ENV.fetch('STLVIEWER_TEAM_ID',''),'CODE_SIGN_STYLE'=>'Automatic','GENERATE_INFOPLIST_FILE'=>'YES','INFOPLIST_FILE'=>'STLViewerShare/Info.plist','CODE_SIGN_ENTITLEMENTS'=>'STLViewerShare/STLViewerShare.entitlements','INFOPLIST_KEY_CFBundleDisplayName'=>'STL Viewer','MARKETING_VERSION'=>marketing_version,'CURRENT_PROJECT_VERSION'=>build_number,'SKIP_INSTALL'=>'YES','APPLICATION_EXTENSION_API_ONLY'=>'YES','SWIFT_OBJC_BRIDGING_HEADER'=>'STLViewer/Bridge.h','OTHER_LDFLAGS'=>'$(inherited) -lz')
end
share.resources_build_phase.add_file_reference(g.new_file('PrivacyInfo.xcprivacy'))
ui=p.new_target(:ui_test_bundle,'STLViewerUITests',:ios,'17.0');ui.add_dependency(app)
ug=p.main_group.new_group('STLViewerUITests','STLViewerUITests');ui.add_file_references([ug.new_file('ViewerUITests.swift')])
ui.build_configurations.each {|c|c.build_settings.merge!('PRODUCT_BUNDLE_IDENTIFIER'=>'info.schreiber.stlviewer.uitests','SWIFT_VERSION'=>'5.0','TARGETED_DEVICE_FAMILY'=>'1,2','GENERATE_INFOPLIST_FILE'=>'YES','TEST_TARGET_NAME'=>'STLViewer')}
p.save
s=Xcodeproj::XCScheme.new
s.configure_with_targets(app,tests)
s.add_test_target(ui)
s.save_as(p.path,'STLViewer',true)
