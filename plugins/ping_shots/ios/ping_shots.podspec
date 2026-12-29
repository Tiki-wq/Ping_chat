Pod::Spec.new do |s|
  s.name             = 'ping_shots'
  s.version          = '1.0.0'
  s.summary          = 'Tells Ping when somebody takes a screenshot.'
  s.description      = 'Passes on the screenshot notification of iOS.'
  s.homepage         = 'https://ping-e0ae9.web.app'
  s.license          = { :type => 'Proprietary', :text => 'Part of Ping.' }
  s.author           = 'Ping'
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '15.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version    = '5.0'
end
