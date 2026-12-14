# frozen_string_literal: true

# End-to-end real-Torch + generated-Docker verification for both vision apps.
# Run from the repository root after enabling the optional ML bundle group.
require "base64"
require "fileutils"
require "json"
require "net/http"
require "open3"
require_relative "../examples/vision_workflows/generate_datasets"

ROOT = File.expand_path("..", __dir__)
EXAMPLES = File.join(ROOT, "examples")
TOKEN = "aura-local-e2e-token"

def run!(*command, chdir:)
  stdout, stderr, status = Open3.capture3(*command, chdir: chdir)
  unless status.success?
    raise "Command failed: #{command.join(" ")}\n#{stdout}\n#{stderr}"
  end
  puts stdout unless stdout.empty?
  warn stderr unless stderr.empty?
end

def wait_for_health(port, timeout_seconds: 90)
  uri = URI("http://127.0.0.1:#{port}/health")
  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout_seconds

  loop do
    begin
      http = Net::HTTP.new(uri.host, uri.port)
      http.open_timeout = 2
      http.read_timeout = 2
      response = http.get(uri.request_uri)
      return if response.is_a?(Net::HTTPSuccess)
    rescue IOError, SystemCallError, Net::OpenTimeout, Net::ReadTimeout
      # Container may still be starting.
    end

    remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
    raise "Timed out waiting for health check on port #{port}" if remaining <= 0

    sleep [1, remaining].min
  end
end

def post_image(port, image_path)
  uri = URI("http://127.0.0.1:#{port}/predict")
  body = JSON.generate(image: Base64.strict_encode64(File.binread(image_path)))
  request = Net::HTTP::Post.new(uri)
  request["Content-Type"] = "application/json"
  request["Authorization"] = "Bearer #{TOKEN}"
  request.body = body
  response = Net::HTTP.start(uri.host, uri.port, open_timeout: 5, read_timeout: 30) { |http| http.request(request) }
  raise "Prediction endpoint returned HTTP #{response.code}: #{response.body}" unless response.code.to_i == 200
  parsed = JSON.parse(response.body)
  labels = parsed.fetch("label")
  unless labels.is_a?(Array) && labels.length == 1 && labels.first.is_a?(Integer)
    raise "Expected one integer class index, got #{labels.inspect}"
  end
  labels.first
end

def verify_app(name:, port:, sample:, expected_label:, image:)
  app_dir = File.join(EXAMPLES, name)
  FileUtils.rm_rf(File.join(app_dir, "models"))
  run!("bundle", "exec", "ruby", "../../bin/aura", "train", "app.aura", chdir: app_dir)
  checkpoint = Dir[File.join(app_dir, "models", "*.pth")].first
  raise "Training did not produce a checkpoint for #{name}" unless checkpoint && File.file?(checkpoint)

  run!("bundle", "exec", "ruby", "../../bin/aura", "deploy", "app.aura", chdir: app_dir)
  image_name = "aura-e2e-#{name.tr("_", "-")}"
  run!("docker", "build", "-t", image_name, ".", chdir: app_dir)

  run_out, run_err, run_status = Open3.capture3("docker", "run", "-d", "-p", "#{port}:#{port}", "-e", "AURA_API_TOKEN=#{TOKEN}", image_name)
  raise "Docker failed to start #{name}: #{run_err}" unless run_status.success?
  cid = run_out.strip
  begin
    wait_for_health(port)
    predicted = post_image(port, File.join(app_dir, sample))
    raise "#{name} predicted class #{predicted}, expected #{expected_label} for #{image}" unless predicted == expected_label
    puts "PASS #{name}: generated Docker API predicted #{image} as class #{predicted}"
  rescue StandardError
    logs_out, logs_err, = Open3.capture3("docker", "logs", cid)
    warn "Docker logs for #{name}:"
    warn logs_out unless logs_out.empty?
    warn logs_err unless logs_err.empty?
    raise
  ensure
    system("docker", "rm", "-f", cid, out: File::NULL, err: File::NULL)
  end
end

AuraVisionFixtures.generate(EXAMPLES)
verify_app(name: "vision_cnn", port: 3800,
           sample: "data/test/horizontal/horizontal_000.pgm",
           expected_label: 0, image: "horizontal grayscale stripe")
verify_app(name: "vision_transfer", port: 3801,
           sample: "data/test/red/red_000.ppm",
           expected_label: 1, image: "red RGB image")

puts "All Aura real-Torch vision workflows passed."
