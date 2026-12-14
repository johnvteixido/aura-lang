# frozen_string_literal: true

module Aura
  # Lightweight semantic pass over the node list. Catches the class of errors a
  # context-free grammar can't: referencing a model in `train`/`evaluate`/`route`
  # that was never defined. Stays silent for valid programs (only raises),
  # which keeps `Aura.transpile` free of side-effects.
  class Analyzer
    KNOWN_PROVIDERS = %i[openai ollama].freeze
    HTTP_VERBS      = %w[get post put patch delete options head].freeze

    def self.analyze(nodes)
      new(nodes).analyze
    end

    def initialize(nodes)
      @nodes = nodes
    end

    TRAINABLE_KINDS = %i[torch transfer].freeze

    def analyze
      models         = @nodes.select { |n| n[:type] == :model }
      defined_models = models.map { |n| n[:name] }
      kinds          = models.each_with_object({}) { |n, h| h[n[:name]] = n[:kind] }
      check_unique_models!(defined_models)
      check_unique_routes!
      check_unique_environment!
      check_providers!
      check_transfer_models!
      check_unique_datasets!
      check_dataset_sources!
      check_dataset_references!
      check_training_options!
      check_environment_seed!
      check_http_verbs!

      @nodes.each do |node|
        case node[:type]
        when :train
          require_model!(defined_models, node[:model], "train")
          require_trainable!(kinds, node[:model], "train")
        when :evaluate
          require_model!(defined_models, node[:model], "evaluate")
          require_trainable!(kinds, node[:model], "evaluate")
        when :route
          require_model!(defined_models, node[:model], "route #{node[:path]}") if node[:model]
        end
      end

      @nodes
    end

    private

    # Only neural-network / transfer models have a trainable `<name>_model`;
    # training an LLM or text model would emit `<name>_model.train` -> NameError.
    def require_trainable!(kinds, name, context)
      kind = kinds[name]
      return if kind.nil? || TRAINABLE_KINDS.include?(kind)

      raise SemanticError,
            "Cannot #{context} model '#{name}' (kind: #{kind}). Only neural_network and " \
            "transfer models can be trained/evaluated."
    end

    # Only the ResNet family has a supported transfer-learning implementation.
    def check_transfer_models!
      supported = %i[resnet18 resnet34 resnet50 resnet101 resnet152]
      @nodes.each do |node|
        next unless node[:type] == :model && node[:kind] == :transfer
        unless supported.include?(node[:base_model])
          raise SemanticError,
                "Unsupported transfer backbone '#{node[:base_model]}'. Supported: #{supported.join(', ')}."
        end
        unless Array(node[:layers]).any? { |layer| layer[:type] == :output }
          raise SemanticError, "Transfer model '#{node[:name]}' must declare output units to replace the pretrained classifier."
        end
        freeze = Array(node[:layers]).find { |layer| layer[:type] == :freeze }
        next unless freeze
        allowed = %i[fc classifier layer_1 layer_2 layer_3 layer_4]
        unless allowed.include?(freeze[:until])
          raise SemanticError,
                "Unsupported freeze target '#{freeze[:until]}' for #{node[:name]}. Supported: #{allowed.join(', ')}."
        end
      end
    end

    def check_unique_datasets!
      names = @nodes.select { |n| n[:type] == :dataset }.map { |n| n[:name] }
      duplicates = names.group_by(&:itself).select { |_, values| values.size > 1 }.keys
      return if duplicates.empty?

      raise SemanticError,
            "Duplicate dataset name#{'s' if duplicates.size > 1}: #{duplicates.join(', ')}."
    end

    def check_dataset_sources!
      supported = %w[image_folder torchvision huggingface]
      torchvision_builtin = %w[mnist fashion-mnist cifar10 cifar100]
      legacy_builtin = %w[mnist fashion-mnist cifar cifar10]
      @nodes.each do |node|
        next unless node[:type] == :dataset
        unless supported.include?(node[:source])
          raise SemanticError,
                "Unsupported dataset source '#{node[:source]}' for '#{node[:name]}'. Supported: #{supported.join(', ')}."
        end
        if node[:path].to_s.empty?
          raise SemanticError, "Dataset '#{node[:name]}' must declare a non-empty path."
        end
        if node[:source] == "torchvision" && !torchvision_builtin.include?(node[:path].downcase)
          raise SemanticError,
                "Unsupported TorchVision dataset '#{node[:path]}'. Supported: #{torchvision_builtin.join(', ')}."
        end
        if node[:source] == "huggingface" && !legacy_builtin.include?(node[:path].downcase)
          raise SemanticError,
                "Unsupported legacy dataset '#{node[:path]}'. Supported: #{legacy_builtin.join(', ')}."
        end

        options = node[:options] || {}
        allowed_options = case node[:source]
                          when "image_folder" then %i[limit]
                          when "torchvision" then %i[split download limit]
                          when "huggingface" then %i[shuffle batch_size]
                          end
        unknown_options = options.keys - allowed_options
        unless unknown_options.empty?
          raise SemanticError,
                "Unsupported option#{'s' if unknown_options.size > 1} #{unknown_options.join(', ')} for dataset '#{node[:name]}'. Supported: #{allowed_options.join(', ')}."
        end
        if options.key?(:split) && !%i[train test].include?(options[:split])
          raise SemanticError, "Dataset '#{node[:name]}' split must be :train or :test."
        end
        if options.key?(:download) && ![true, false].include?(options[:download])
          raise SemanticError, "Dataset '#{node[:name]}' download must be true or false."
        end
        if options.key?(:limit) && !(options[:limit].is_a?(Integer) && options[:limit].positive?)
          raise SemanticError, "Dataset '#{node[:name]}' limit must be a positive integer."
        end
        if options.key?(:shuffle) && ![true, false].include?(options[:shuffle])
          raise SemanticError, "Dataset '#{node[:name]}' shuffle must be true or false."
        end
        if options.key?(:batch_size) && !(options[:batch_size].is_a?(Integer) && options[:batch_size].positive?)
          raise SemanticError, "Dataset '#{node[:name]}' batch_size must be a positive integer."
        end
      end
    end

    def check_dataset_references!
      declared = @nodes.select { |n| n[:type] == :dataset }.map { |n| n[:name] }
      return if declared.empty?

      @nodes.each do |node|
        next unless %i[train evaluate].include?(node[:type])
        next if declared.include?(node[:dataset])
        legacy = @nodes.select { |d| d[:type] == :dataset && d[:source] == "huggingface" }
        next if legacy.any? { |d| node[:dataset] == "#{d[:name]}/test" }
        next if File.extname(node[:dataset].to_s).downcase == ".csv"

        raise SemanticError,
              "Unknown dataset '#{node[:dataset]}' referenced by #{node[:type]}. Declared datasets: #{declared.join(', ')}."
      end
    end

    def check_training_options!
      optimizer_names = %i[adam adamw sgd rmsprop adagrad]
      loss_names = %i[cross_entropy mse bce bce_with_logits nll]
      scheduler_names = %i[step_lr exponential_lr cosine_annealing_lr]

      @nodes.each do |node|
        next unless node[:type] == :train
        config = node[:config] || {}

        { epochs: config[:epochs], batch_size: config[:batch_size] }.each do |key, value|
          next if value.nil?
          unless value.is_a?(Integer) && value.positive?
            raise SemanticError, "Training option '#{key}' must be a positive integer for model '#{node[:model]}'."
          end
        end

        learning_rate = config[:lr]
        if learning_rate && (!learning_rate.is_a?(Numeric) || learning_rate <= 0)
          raise SemanticError, "Learning rate must be a positive number for model '#{node[:model]}'."
        end
        if config[:optimizer] && !optimizer_names.include?(config[:optimizer])
          raise SemanticError,
                "Unsupported optimizer '#{config[:optimizer]}'. Supported: #{optimizer_names.join(', ')}."
        end
        if config[:loss] && !loss_names.include?(config[:loss])
          raise SemanticError,
                "Unsupported loss '#{config[:loss]}'. Supported: #{loss_names.join(', ')}."
        end
        if config[:scheduler] && !scheduler_names.include?(config[:scheduler])
          raise SemanticError,
                "Unsupported scheduler '#{config[:scheduler]}'. Supported: #{scheduler_names.join(', ')}."
        end
        if config[:metrics] && config[:metrics] != :accuracy
          raise SemanticError, "Unsupported metric '#{config[:metrics]}'. Currently supported: accuracy."
        end
      end
    end

    def check_environment_seed!
      env = @nodes.find { |n| n[:type] == :environment }
      seed = env && env[:settings] && env[:settings][:seed]
      return if seed.nil?
      return if seed.is_a?(Integer) && seed >= 0

      raise SemanticError, "Environment seed must be a non-negative integer."
    end

    # A single `environment` block is generated into one `AuraConfig`; multiple
    # blocks would redefine the same class/constant.
    def check_unique_environment!
      envs = @nodes.count { |n| n[:type] == :environment }
      return if envs <= 1

      raise SemanticError, "Multiple `environment` blocks found (#{envs}); declare at most one."
    end

    # LLM models compile to a provider-specific HTTP client; an unknown provider
    # would otherwise be silently treated as OpenAI.
    def check_providers!
      @nodes.each do |node|
        next unless node[:type] == :model && node[:kind] == :llm
        next if KNOWN_PROVIDERS.include?(node[:provider])

        raise SemanticError,
              "Unknown LLM provider '#{node[:provider]}' for model '#{node[:name]}'. " \
              "Supported: #{KNOWN_PROVIDERS.join(', ')}."
      end
    end

    # A route's verb becomes a Sinatra DSL method; reject anything that isn't a
    # real HTTP verb so it fails at compile time, not at boot.
    def check_http_verbs!
      @nodes.each do |node|
        next unless node[:type] == :route
        next if HTTP_VERBS.include?(node[:method].to_s.downcase)

        raise SemanticError,
              "Unsupported HTTP method '#{node[:method]}' in route #{node[:path]}. " \
              "Supported: #{HTTP_VERBS.join(', ')}."
      end
    end

    # A model name must be unique: two definitions would both generate the same
    # class/accessor, silently shadowing one another.
    def check_unique_models!(names)
      dups = names.group_by(&:itself).select { |_, v| v.size > 1 }.keys
      return if dups.empty?

      raise SemanticError,
            "Duplicate model name#{'s' if dups.size > 1}: #{dups.join(', ')}. Each model must have a unique name."
    end

    # The same HTTP verb + path can't be routed twice -- the second handler
    # would be unreachable.
    def check_unique_routes!
      seen = {}
      @nodes.select { |n| n[:type] == :route }.each do |route|
        key = "#{route[:method].to_s.upcase} #{route[:path]}"
        raise SemanticError, "Duplicate route: #{key} is defined more than once." if seen[key]

        seen[key] = true
      end
    end

    def require_model!(defined_models, name, context)
      return if name.nil? || defined_models.include?(name)

      known = defined_models.empty? ? "(none)" : defined_models.join(", ")
      raise SemanticError, "Undefined model '#{name}' referenced in #{context}. Defined models: #{known}"
    end
  end
end
