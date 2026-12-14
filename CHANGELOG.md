# Changelog

## [1.4.0] - Unreleased

### Added
- Real TorchVision image_folder and built-in dataset adapters with shared train/inference transforms.
- Base64 image upload decoding for generated inference routes, including grayscale/RGB channel handling and ImageNet normalization for transfer models.
- Real ResNet18 transfer learning with a replacement fc classifier, pretrained weights during training, and selectable frozen backbone stages.
- Fail-closed model checkpoint loading in serving mode and directory creation for saved state dictionaries.
- Reproducible grayscale CNN and RGB ResNet18 end-to-end examples, deterministic PGM/PPM fixtures, and a Docker acceptance runner.

### Fixed
- Transfer models no longer call a nonexistent TorchVision factory or attach a classifier after the pretrained 1,000-class output.
- Generated Torch Dockerfiles install a pinned CPU LibTorch/Torch.rb/TorchVision stack and include trained model checkpoints.
- Semantic analysis rejects unsupported transfer backbones, unsupported freeze targets, duplicate dataset names, and unsupported dataset sources.

### Compatibility
- The core framework remains compatible with Ruby 3.2+. The optional native ML group pins Torch.rb 0.27 and TorchVision 0.5 and requires Ruby 3.3+.
- The legacy red-datasets adapter remains available for older Aura files without explicit dataset declarations.


All notable changes to Aura are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/), and the project aims to follow
[Semantic Versioning](https://semver.org/).

## [1.3.0]

A correctness + feature release driven by a full-project audit.

### Fixed
- **Conv model without an explicit `input shape` no longer emits uncompilable
  Ruby** (`Conv2d.new(, …)`); channels default to 1.
- **`train`/`evaluate` on an LLM or text model is now a compile-time error**
  (it previously generated `<model>_model.train` → NameError).
- **Transfer models use the correct module `TorchVision::Models`** (was the
  non-existent `Torchvision::Models`).
- **Multiple `environment` blocks are rejected** (they redefined `AuraConfig`).
- **Torch inference routes guard a missing input key** (`halt 400`) and rescue
  errors as JSON instead of 500-ing with a stack trace.

### Added
- **Sequence layers**: `layer embedding vocab:, dim:`, `layer lstm units:`,
  `layer gru units:` (RNNs take the last timestep). Best-effort — compile/stub
  verified, validate against your torch-rb.
- **LLM configuration**: `model x from openai "id" do system "…"; temperature 0.7;
  max_tokens 500 end`, threaded into the OpenAI/Ollama request.
- **Output post-processing**: `predict(x) as :label` returns class indices
  (argmax) instead of raw logits.
- **Automatic `/health` endpoint** for every served app.
- **CSV datasets**: `train m on "data.csv"` reads a CSV (last column = label).
- **Type-aware Dockerfiles**: Torch apps now install `torch-rb torchvision
  red-datasets` and include LibTorch setup guidance; LLM/text apps stay slim.

### Changed
- Version bumped to 1.3.0. Suite grew to 65 examples (incl. execution tests for
  sequence models, CSV training, `/health`, and `as :label`).

> Note: new Torch ops (RNNs, scheduler args, CIFAR loader, the Torch Dockerfile)
> are compile/stub-verified, not run against LibTorch in CI.

## [1.2.2]

### Fixed
- **Inference now works for CNN models.** Routes reshape the JSON payload to the
  model's input dims via `aura_input_tensor` and run under `eval` + `no_grad`,
  instead of passing a bare array straight into a Conv2d (which crashed).
- **LR schedulers get correct constructor arguments** per type (`StepLR`,
  `ExponentialLR` → `gamma`, `CosineAnnealingLR` → `t_max`) instead of a
  hard-coded `step_size:`.
- **Route paths and HTTP verbs are validated/escaped** — paths are emitted via
  `inspect` (no broken Ruby on a `'` in the path); unknown verbs are rejected at
  compile time.

### Added / changed
- **Training is separated from serving.** Training and evaluation only run in
  training mode (`aura train <file>`, i.e. `AURA_TRAIN=1`); `aura run` loads
  weights and serves without retraining on every boot.
- **Unknown LLM providers are rejected** at compile time (previously any provider
  silently became OpenAI). Supported: `openai`, `ollama`.
- **Hardened LLM clients** — connection/read timeouts, non-2xx handling, and
  rescue around the request.
- **Hardened auth** — constant-time bearer-token comparison
  (`Rack::Utils.secure_compare`) and an explicit refusal when `AURA_API_TOKEN`
  is unset.
- **`environment device`** is honored: `device :cpu` forces CPU; otherwise the
  app auto-selects CUDA when available.
- New `aura train` CLI command; expanded runtime tests now execute the training
  loop (stubbed Torch) and assert training is skipped while serving.

## [1.2.1]

### Fixed
- Inline and trailing `# ...` comments are stripped before parsing (previously
  only full-line comments were). `#` inside string literals is preserved.
- Numeric literals support scientific notation (`1e-4`) and negative values;
  string literals support escaped quotes (`\"`).
- Generated apps start the web server under `aura run` (emit `set :run, true`).
- Use the correct Torch CUDA API (`Torch::CUDA.available?`).
- Route handlers read the request payload using the key named in
  `model.predict(<key>)` rather than a fixed key.

### Added
- Complete training and evaluation loops: forward/backward/optimizer step,
  optional accuracy metric, learning-rate scheduler stepping, and an automatic
  `save weights` call after training.
- Dataset loading for the bundled red-datasets sets (MNIST, Fashion-MNIST,
  CIFAR), with a clear error and extension point for other sources.
  Environment variables are loaded from `.env` via dotenv.
- Transfer-learning models apply `freeze` / `unfreeze all` to the pretrained
  backbone and build a classification head from `output units:`.
- Bearer-token authentication for `authenticate with`
  (`Authorization: Bearer <token>`).
- Semantic validation for duplicate model names and duplicate routes.
- Vercel deployment for LLM-only apps via `aura deploy <file> --target vercel`
  (generates `vercel.json` and a Rack entrypoint); Torch apps are directed to
  the container/`Dockerfile` path.
- Runtime test suite that boots generated apps and exercises their routes.

### Changed
- The gem version is sourced from `Aura::VERSION` (single source of truth).
- Added `rake build` / `rake release` and `rake bump:patch|minor|major`.
- The release workflow runs the full test suite, triggers on version tags, and
  publishes to RubyGems via Trusted Publishing (OIDC).

## [1.2.0]

This release makes the framework actually implement what it has long advertised.
Previously the transpiler parsed the DSL but emitted little real code (models
compiled to an identity `forward`, training/routes/datasets produced nothing,
and `aura deploy` referenced a method that did not exist). The compiler has been
rebuilt into a real, modular pipeline.

### Added
- **Real neural-network code generation.** `neural_network` models now compile
  to `Torch::NN::Module` subclasses with a genuine `forward` pass. Supported
  layers: `input shape(...)` (with optional `do ... end` preprocessing block),
  `input text`, `conv2d`, `maxpool2d`, `batchnorm`, `flatten`, `dense`,
  `dropout`, and `output`. Tensor shapes are tracked so `Conv2d` in-channels and
  `Linear` in-features are computed automatically.
- **Real training loops.** `train` emits optimizer, loss criterion, optional LR
  scheduler, and an epoch loop. New options: `batch_size`, `metrics`.
- **Web serving.** `route` blocks compile to classic-Sinatra handlers (with
  `format :json`, `authenticate with`), and `run web on port:` boots the server.
- **LLM models.** `model <name> from openai "..."` / `from ollama "..."` compile
  to HTTP client methods (no training loop emitted for LLM models).
- **`evaluate <model> on "..."`**, **environment config** (`class AuraConfig`),
  **dataset** declarations, and model persistence (`save weights to` /
  `load weights from`).
- **`Aura.parse`** public entry point and **`Aura.build_docker`** (backs
  `aura deploy`, generating a `Dockerfile` + `.dockerignore`).
- **Diagnostics.** Parse failures become `Aura::ParseError` with line/column and
  a source snippet; a semantic pass raises `Aura::SemanticError` for references
  to undefined models in `train`/`route`/`evaluate`.
- **Comment support** (`# ...`) in `.aura` files, plus tolerance for blank lines.
- New tests: `test_examples.rb` (every example/scaffold transpiles to compilable
  Ruby) and `test_diagnostics.rb`.

### Changed
- The compiler was split from a single `lib/aura.rb` into focused modules under
  `lib/aura/` (`parser`, `transformer`, `analyzer`, `codegen`, `emitter`,
  `diagnostics`, `docker`, `version`).
- Code generation uses an indentation-aware emitter instead of string
  concatenation, and classic Sinatra (`require "sinatra"`).
- `aura init` now scaffolds a parseable app and reports `Created Aura project`;
  `aura run <missing>` writes a starter template; CLI output is ASCII-only.
- `torch-rb` is now an **optional** dependency (required only to run models), so
  the gem installs and CI passes without LibTorch present.
- Version is sourced from a single `Aura::VERSION` constant (the CLI banner no
  longer drifts from the gem version).

### Removed
- Stray scratch files committed at the repo root and a checked-in `*.gem` build
  artifact.
