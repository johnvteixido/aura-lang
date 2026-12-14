require "minitest/autorun"
require_relative "../lib/aura"

class TestVisionExamples < Minitest::Test
  EXAMPLES = Dir[File.expand_path("../examples/vision_*/app.aura", __dir__)].sort.freeze

  def test_tabular_torch_docker_omits_torchvision_and_libvips
    dockerfile = Aura::Docker.dockerfile("app.rb", torch: true, vision: false)
    assert_includes dockerfile, "torch-rb"
    refute_includes dockerfile, "gem install torchvision"
    refute_includes dockerfile, "libvips42"
  end

  def test_vision_torch_docker_includes_torchvision_and_libvips
    dockerfile = Aura::Docker.dockerfile("app.rb", torch: true, vision: true)
    assert_match(/\nRUN gem install torchvision -v 0\.5\.1\n/, dockerfile)
    assert_includes dockerfile, "libvips42"
  end

  def test_tabular_torch_models_do_not_require_vision_gems
    source = <<~AURA
      model classifier neural_network do
        input shape(10)
        output units: 2, activation: :linear
      end
    AURA
    code = Aura.transpile(source)
    assert_includes code, 'require "torch"'
    refute_includes code, 'require "torchvision"'
    refute_includes code, 'require "vips"'
    refute_includes code, 'require "base64"'
  end

  def test_tabular_routes_reject_base64_without_loading_vision_helper
    source = <<~AURA
      model classifier neural_network do
        input shape(10)
        output units: 2, activation: :linear
      end

      route "/predict" post do
        output prediction from classifier.predict(input) format :json
      end

      run web on port: 3900
    AURA
    code = Aura.transpile(source)
    assert RubyVM::InstructionSequence.compile(code)
    assert_includes code, "This model accepts numeric tensor arrays"
    refute_includes code, "def aura_image_tensor"
    refute_includes code, "rescue Vips::Error"
  end

  def test_legacy_mnist_declaration_remains_supported
    source = <<~AURA
      dataset "mnist" from huggingface "mnist"

      model classifier neural_network do
        input shape(28, 28, 1)
        output units: 10, activation: :linear
      end

      train classifier on "mnist" do
        epochs 1
      end

      evaluate classifier on "mnist/test"
    AURA
    code = Aura.transpile(source)
    assert RubyVM::InstructionSequence.compile(code)
    assert_includes code, 'require "datasets"'
    assert_includes code, 'Datasets::MNIST.new(type: dataset_type)'
    refute_includes code, 'require "torchvision"'
    refute_includes code, 'require "vips"'
  end

  def test_both_real_torch_vision_examples_exist
    assert_equal 2, EXAMPLES.length
  end

  EXAMPLES.each do |path|
    name = File.basename(File.dirname(path))
    define_method(:"test_#{name}_generates_valid_ruby_and_real_vision_pipeline") do
      code = Aura.transpile(File.read(path, encoding: "UTF-8"))
      assert RubyVM::InstructionSequence.compile(code),
             "Generated Ruby for #{name} should compile"
      assert_includes code, "TorchVision::Datasets::ImageFolder"
      assert_includes code, "def aura_image_tensor(encoded, channels:, size:, imagenet: false)"
      assert_includes code, "aura_image_tensor"
      assert_includes code, "AuraChannelTransform"
      assert_includes code, "def initialize(channels)\n    super()"
      assert_includes code, "Torch.manual_seed(1337)"
      assert_includes code, "Torch::Utils::Data::DataLoader"
      assert_includes code, "state_dict.transform_values { |tensor| tensor.cpu }"
      assert_includes code, "Torch.save(state, path)"
      assert_includes code, "load_state_dict"
      assert_includes code, "AURA_TRAIN"
      assert_includes code, "HTTP_AUTHORIZATION"
    end
  end

  def test_transfer_example_replaces_real_resnet_classifier
    path = EXAMPLES.find { |item| item.include?("vision_transfer") }
    code = Aura.transpile(File.read(path, encoding: "UTF-8"))
    assert_includes code, "TorchVision::Models::ResNet18.new"
    assert_includes code, "@base.fc = Torch::NN::Linear.new(@base.fc.in_features, 2)"
    assert_includes code, "@base.parameters.each { |parameter| parameter.requires_grad = false }"
    assert_includes code, '@frozen_backbone_modules = ["bn1", "layer1", "layer2", "layer3", "layer4"]'
    assert_includes code, "if training"
    assert_includes code, "@base.train"
    assert_includes code, "@base.eval"
    assert_includes code, '@frozen_backbone_modules.each { |name| @base.public_send(name).eval }'
    assert_includes code, "pretrained: ENV[\"AURA_TRAIN\"] == \"1\""
  end

  def test_cnn_example_builds_grayscale_convolutional_network
    path = EXAMPLES.find { |item| item.include?("vision_cnn") }
    code = Aura.transpile(File.read(path, encoding: "UTF-8"))
    assert_includes code, "Torch::NN::Conv2d.new(1, 8, 3"
    assert_includes code, "Torch::NN::Linear.new(1568, 16)"
    assert_includes code, "tensor.permute([0, 3, 1, 2])"
  end
  def test_unfrozen_resnet_tracks_parent_training_and_eval_mode
    source = <<~AURA
      model vision transfer from :resnet18 do
        output units: 3, activation: :linear
      end
    AURA
    code = Aura.transpile(source)
    assert RubyVM::InstructionSequence.compile(code)
    assert_includes code, "@base.train(training)"
  end

  def test_partial_resnet_freezing_keeps_frozen_batch_norm_layers_in_eval
    source = <<~AURA
      model vision transfer from :resnet18 do
        freeze until :layer_4
        output units: 3, activation: :linear
      end
    AURA
    code = Aura.transpile(source)
    assert RubyVM::InstructionSequence.compile(code)
    assert_includes code, '["layer4", "fc"].include?(group)'
    assert_includes code, "@freeze_backbone = true"
    assert_includes code, "if training"
    assert_includes code, "@base.train"
    assert_includes code, "@base.eval"
    assert_includes code, '@frozen_backbone_modules = ["bn1", "layer1", "layer2", "layer3"]'
    assert_includes code, '@frozen_backbone_modules.each { |name| @base.public_send(name).eval }'
  end

end
