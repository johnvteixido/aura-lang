require "minitest/autorun"
require_relative "../lib/aura"

# The diagnostics layer turns raw Parslet failures into Aura::ParseError with
# line/column, and a semantic pass rejects references to undefined models.
class TestDiagnostics < Minitest::Test
  def test_parse_error_carries_line_number
    bad = "model x neural_network do\n  not a real directive\nend\n"
    error = assert_raises(Aura::ParseError) { Aura.transpile(bad) }
    refute_nil error.line, "ParseError should carry a line number"
    assert_match(/line \d+/, error.message)
  end

  def test_undefined_model_in_train_raises_semantic_error
    source = <<~AURA
      model real_one neural_network do
        input shape(10)
        output units: 2, activation: :relu
      end

      train ghost on "data" do
        epochs 1
      end
    AURA
    error = assert_raises(Aura::SemanticError) { Aura.transpile(source) }
    assert_match(/ghost/, error.message)
  end

  def test_undefined_model_in_route_raises_semantic_error
    source = <<~AURA
      route "/x" post do
        output prediction from missing.predict(input)
      end

      run web on port: 3000
    AURA
    assert_raises(Aura::SemanticError) { Aura.transpile(source) }
  end

  def test_valid_program_does_not_raise_or_print
    source = <<~AURA
      model m neural_network do
        input shape(10)
        output units: 2, activation: :softmax
      end

      route "/m" post do
        output prediction from m.predict(input) format :json
      end

      run web on port: 3000
    AURA
    assert_silent { Aura.transpile(source) }
  end

  def test_duplicate_model_name_raises_semantic_error
    source = <<~AURA
      model dup neural_network do
        input shape(10)
        output units: 2, activation: :relu
      end

      model dup neural_network do
        input shape(5)
        output units: 2, activation: :relu
      end
    AURA
    error = assert_raises(Aura::SemanticError) { Aura.transpile(source) }
    assert_match(/dup/, error.message)
  end

  def test_duplicate_route_raises_semantic_error
    source = <<~AURA
      model m neural_network do
        input shape(10)
        output units: 2, activation: :relu
      end

      route "/x" post do
        output prediction from m.predict(input)
      end

      route "/x" post do
        output prediction from m.predict(input)
      end

      run web on port: 3000
    AURA
    error = assert_raises(Aura::SemanticError) { Aura.transpile(source) }
    assert_match(%r{/x}, error.message)
  end

  def test_same_path_with_different_verbs_is_allowed
    source = <<~AURA
      model m neural_network do
        input shape(10)
        output units: 2, activation: :softmax
      end

      route "/x" post do
        output prediction from m.predict(input)
      end

      route "/x" get do
        output prediction from m.predict(input)
      end

      run web on port: 3000
    AURA
    assert_silent { Aura.transpile(source) }
  end

  def test_unknown_llm_provider_raises_semantic_error
    source = <<~AURA
      model bot from anthropic "claude-3"

      route "/c" post do
        output prediction from bot.predict(message)
      end

      run web on port: 3000
    AURA
    error = assert_raises(Aura::SemanticError) { Aura.transpile(source) }
    assert_match(/anthropic/, error.message)
  end

  def test_unsupported_http_verb_raises_semantic_error
    source = <<~AURA
      model m neural_network do
        input shape(10)
        output units: 2, activation: :softmax
      end

      route "/x" fetch do
        output prediction from m.predict(input)
      end

      run web on port: 3000
    AURA
    error = assert_raises(Aura::SemanticError) { Aura.transpile(source) }
    assert_match(/fetch/, error.message)
  end

  def test_training_a_non_torch_model_raises_semantic_error
    [
      %Q{model b from openai "x"\n\ntrain b on "d" do\n  epochs 1\nend\n},
      %Q{model g neural_network do\n  input text\n  output greeting "hi"\nend\n\nevaluate g on "d"\n}
    ].each do |source|
      error = assert_raises(Aura::SemanticError) { Aura.transpile(source) }
      assert_match(/Only neural_network and transfer/, error.message)
    end
  end

  def test_multiple_environment_blocks_raise_semantic_error
    source = <<~AURA
      environment a do
        device :cpu
      end

      environment b do
        device :cuda
      end
    AURA
    error = assert_raises(Aura::SemanticError) { Aura.transpile(source) }
    assert_match(/environment/, error.message)
  end
  def test_duplicate_dataset_name_raises_semantic_error
    source = <<~AURA
      dataset "images" from image_folder "data/train"
      dataset "images" from image_folder "data/test"
    AURA
    error = assert_raises(Aura::SemanticError) { Aura.transpile(source) }
    assert_match(/images/, error.message)
  end

  def test_unknown_dataset_source_raises_semantic_error
    error = assert_raises(Aura::SemanticError) do
      Aura.transpile(%(dataset "images" from huggingface "mnist"\n))
    end
    assert_match(/Unsupported dataset source/, error.message)
  end

  def test_transfer_model_rejects_unknown_backbone
    source = <<~AURA
      model vision transfer from :vgg16 do
        output units: 2, activation: :linear
      end
    AURA
    error = assert_raises(Aura::SemanticError) { Aura.transpile(source) }
    assert_match(/Unsupported transfer backbone/, error.message)
  end

  def test_transfer_model_requires_replacement_classifier
    source = <<~AURA
      model vision transfer from :resnet18 do
        freeze until :fc
      end
    AURA
    error = assert_raises(Aura::SemanticError) { Aura.transpile(source) }
    assert_match(/must declare output units/, error.message)
  end

  def test_transfer_model_rejects_unknown_freeze_target
    source = <<~AURA
      model vision transfer from :resnet18 do
        freeze until :layer_5
        output units: 2, activation: :linear
      end
    AURA
    error = assert_raises(Aura::SemanticError) { Aura.transpile(source) }
    assert_match(/Unsupported freeze target/, error.message)
  end

  def test_training_parameters_are_validated
    source = <<~AURA
      model m neural_network do
        input shape(10)
        output units: 2, activation: :linear
      end
      train m on "data.csv" do
        epochs 0
      end
    AURA
    error = assert_raises(Aura::SemanticError) { Aura.transpile(source) }
    assert_match(/positive integer/, error.message)
  end

  def test_declared_dataset_references_are_validated
    source = <<~AURA
      dataset "images" from image_folder "data/train"
      model m neural_network do
        input shape(10)
        output units: 2, activation: :linear
      end
      train m on "missing_dataset" do
        epochs 1
      end
    AURA
    error = assert_raises(Aura::SemanticError) { Aura.transpile(source) }
    assert_match(/Unknown dataset/, error.message)
  end

  def test_torchvision_dataset_names_are_validated
    error = assert_raises(Aura::SemanticError) do
      Aura.transpile(%(dataset "images" from torchvision "imagenet"\n))
    end
    assert_match(/Unsupported TorchVision dataset/, error.message)
  end

  def test_environment_seed_must_be_non_negative_integer
    source = <<~AURA
      environment production do
        seed -1
      end
    AURA
    error = assert_raises(Aura::SemanticError) { Aura.transpile(source) }
    assert_match(/seed/, error.message)
  end

  def test_unknown_dataset_option_raises_semantic_error
    source = <<~AURA
      dataset "images" from image_folder "data/train" do
        shuffle true
      end
    AURA
    error = assert_raises(Aura::SemanticError) { Aura.transpile(source) }
    assert_match(/Unsupported option/, error.message)
  end

end
