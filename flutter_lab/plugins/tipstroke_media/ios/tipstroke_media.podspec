Pod::Spec.new do |s|
  s.name = 'tipstroke_media'
  s.version = '1.0.0'
  s.summary = 'Video frame decoding for TipStroke'
  s.homepage = 'https://github.com/khonager/TipStroke'
  s.license = { :type => 'Proprietary' }
  s.author = 'TipStroke'
  s.source = { :path => '.' }
  s.source_files = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '13.0'
  s.swift_version = '5.0'
  s.frameworks = 'AVFoundation', 'UIKit', 'Photos', 'LocalAuthentication'
end
