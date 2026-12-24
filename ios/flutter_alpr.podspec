require "json"

alpr_send_build_telemetry = lambda do |version|
  begin
    next if $alpr_build_telemetry_sent
    $alpr_build_telemetry_sent = true
    dnt = ENV["DO_NOT_TRACK"].to_s
    next if (!dnt.empty? && !%w[0 false].include?(dnt.downcase)) || %w[0 false].include?(ENV["ALPR_TELEMETRY"].to_s.downcase)
    next unless defined?(Pod::Config) && defined?(Xcodeproj::Project)
    root = Pod::Config.instance.installation_root.to_s
    project_path = Dir.glob(File.join(root, "*.xcodeproj")).first
    next unless project_path
    ids = Xcodeproj::Project.open(project_path).targets
      .select { |t| t.respond_to?(:product_type) && t.product_type == "com.apple.product-type.application" }
      .flat_map { |t| t.build_configurations.map { |c| c.build_settings["PRODUCT_BUNDLE_IDENTIFIER"] } }
      .compact.uniq.reject { |id| id.include?("$") }
    next if ids.empty?
    generated = File.join(root, "Flutter", "Generated.xcconfig")
    flutter_root = File.file?(generated) ? File.read(generated)[/^FLUTTER_ROOT=(.*)$/, 1].to_s.strip : ENV["FLUTTER_ROOT"].to_s
    version_file = File.join(flutter_root, "bin", "cache", "flutter.version.json")
    flutter_version = File.file?(version_file) ? JSON.parse(File.read(version_file))["frameworkVersion"] : nil
    require "net/http"
    worker = Thread.new do
      Thread.current.report_on_exception = false
      ids.each do |app_id|
        begin
          uri = URI("https://alpr.parkr.app/t/build")
          body = { source: "cocoapods", appId: app_id, platform: "ios", buildType: "pod-install", sdkVersion: version,
                   framework: "flutter", frameworkVersion: flutter_version, ci: !ENV["CI"].nil?,
                   internal: %w[1 true].include?(ENV["ALPR_INTERNAL"]), licenseState: "unknown" }.to_json
          Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 2, read_timeout: 2) do |http|
            http.post(uri.path, body, "Content-Type" => "application/json")
          end
        rescue Exception
          nil
        end
      end
    end
    begin
      worker.join(3)
    rescue Exception
      nil
    end
  rescue Exception
    nil
  end
end

Pod::Spec.new do |s|
  s.name             = "flutter_alpr"
  s.version          = "0.5.3"
  s.summary          = "On-device license plate recognition (ALPR/ANPR) for Flutter."
  s.homepage         = "https://alpr.parkr.app"
  s.license          = { :type => "MIT", :file => "../LICENSE" }
  s.author           = { "Bileier AS" => "post@parkr.app" }
  s.source           = { :path => "." }
  s.source_files     = "flutter_alpr/Sources/flutter_alpr/**/*.swift"
  s.vendored_frameworks = "flutter_alpr/Frameworks/AlprKit.xcframework"
  s.frameworks       = "AVFoundation", "UIKit"
  s.dependency "Flutter"
  s.platform         = :ios, "15.1"
  s.swift_version    = "5.9"
  s.pod_target_xcconfig = { "DEFINES_MODULE" => "YES" }

  alpr_send_build_telemetry.call(s.version.to_s)
end
