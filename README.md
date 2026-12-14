# 🌟 Aura: The Advanced AI Web Framework (v1.3.0)

**A [RootSpace.app](https://rootspace.app) Product**  
**Founded and Developed by [John V. Teixido](https://github.com/johnvteixido)**

[![Ruby Version](https://img.shields.io/badge/ruby-3.2%2B-brightgreen.svg)](https://ruby-lang.org)
[![Gem Version](https://img.shields.io/gem/v/aura-lang?color=blue)](https://rubygems.org/gems/aura-lang)

Aura is a **professional-grade AI Web Framework** that allows you to build, train, and deploy advanced AI models in a single declarative file. By combining **Torch-rb**, **Torchvision**, and **Sinatra**, Aura bridges the gap between deep learning research and production web services.

## 🚀 Key Features
- **Layers**: `conv2d`, `maxpool2d`, `batchnorm`, `dropout`, `dense`, plus
  sequence layers `embedding`, `lstm`, and `gru`.
- **Transfer Learning**: Bootstrap with pre-trained architectures (ResNet, etc.)
  via `transfer from :model_name`, with `freeze`/`unfreeze` and a new head.
- **Advanced Training**: Declarative LR schedulers (`StepLR`, `ExponentialLR`,
  `CosineAnnealingLR`), optimizers, metrics, and a `train`/`serve` split.
- **Datasets**: built-in MNIST / Fashion-MNIST / CIFAR loaders, plus **CSV**
  (`train m on "data.csv"`).
- **LLMs**: `from openai` / `from ollama` with a config block (`system`,
  `temperature`, `max_tokens`).
- **Serving**: typed JSON routes, bearer-token auth, `predict(...) as :label`
  post-processing, and an automatic `/health` endpoint.
- **Model Persistence**: native `save` / `load` weight primitives.
- **Deployment**: type-aware Dockerfiles and a Vercel target (`aura deploy`).

## 🛠️ Installation
```bash
gem install aura-lang
```

> **Torch is optional.** Parsing, transpiling (`aura check`), and building
> (`aura build` / `aura deploy`) work out of the box. Training and running
> models additionally require [`torch-rb`](https://github.com/ankane/torch.rb)
> and LibTorch, [`torchvision`](https://github.com/ankane/torchvision-ruby), `ruby-vips`, and the system libvips library. The native ML stack requires Ruby 3.3+ and is not supported on native Windows; use WSL2/Ubuntu or Linux containers.

### 🔨 Local Installation (From Source)
If you are developing Aura or want to use the latest unreleased version:
```bash
git clone https://github.com/johnvteixido/aura-lang
cd aura-lang
gem build aura-lang.gemspec
gem install ./aura-lang-1.3.0.gem
```

## 🧠 Example: Transfer Learning Image API
Build a professional Image Classifier in seconds:

```aura
# Scaffolding a production vision API
environment production do
  device :cuda
  log_level :info
end

model vision transfer from :resnet18 do
  # Fine-tune the final residual stage and new head while freezing earlier features
  freeze until :layer_4
  output units: 10, activation: :linear
  save weights to "models/vision.pth"
  load weights from "models/vision.pth"
end

dataset "imagenet_subset" from image_folder "data/train"

train vision on "imagenet_subset" do
  epochs 20
  optimizer :adam, learning_rate: 0.0001
  scheduler :step_lr # Advanced LR scheduling
end

route "/v1/classify" post do
  authenticate with :token
  output prediction from vision.predict(image)
end

run web on port: 8080
```

> **What runs out of the box:** `aura check` / `build` / `deploy` transpile this
> to a standalone Sinatra app with no extra setup. **Image training and serving**
> need [`torch-rb`](https://github.com/ankane/torch.rb), LibTorch,
> [`torchvision`](https://github.com/ankane/torchvision-ruby), `ruby-vips`,
> and the system libvips library. Use `image_folder` for class-organized image
> directories, or `torchvision` for supported MNIST / Fashion-MNIST / CIFAR
> datasets. Legacy `huggingface` MNIST-style declarations remain supported
> through [red-datasets](https://github.com/red-data-tools/red-datasets).

## 🏗️ Commands
- `aura init <name>`: Scaffold a new production project.
- `aura train <file>`: Train the models, persist weights, then exit.
- `aura run <file>`: Serve the app (loads saved weights; does **not** retrain).
- `aura check <file>`: Transpile and preview the generated Ruby.
- `aura build <file>`: Export to standalone Ruby.
- `aura deploy <file>`: Generate a production `Dockerfile` (add `--target vercel` for LLM-only apps).
- `aura console`: Interactive debugging with app context.

> Training and serving are separate: `aura train` runs the `train`/`evaluate`
> blocks and saves weights; `aura run` loads those weights and serves, so the
> server never retrains on boot.

## 🚢 Deployment
- **Torch apps** (neural networks, transfer learning, training) run on a
  container host (Fly.io, Render, Cloud Run; GPU via Modal or Replicate).
  `aura deploy <file>` generates a production `Dockerfile`. Torch model servers
  need LibTorch and a long-lived process, so they are not suited to serverless
  platforms.
- **LLM-only / text apps** (`from openai` / `from ollama`) run on Vercel's Ruby
  runtime via `aura deploy <file> --target vercel`, or on any container host.

## 📈 Roadmap
- [x] CNN & Convolutional Layers
- [x] Model Persistence (v1.1)
- [x] Transfer Learning & Schedulers (v1.2)
- [x] Sequence layers (Embedding/LSTM/GRU), LLM config, CSV datasets (v1.3)
- [ ] Distributed Training (v1.4)
- [ ] Native RAG (Retrieval Augmented Generation) Primitives (v1.5)

## ☕ Support Aura Development
Aura is an open-source project by RootSpace.app. If you find the framework useful, please consider supporting its development.

**[Support Aura on Stripe (Choose what you pay)](https://donate.stripe.com/9B66oH2hHbci9ZNd5jc7u00)**  
*All donations go directly towards maintaining the infrastructure and developing new features like v1.4 Distributed Training.*

## 📜 License
MIT


## Real Torch vision workflows

Aura includes two end-to-end computer-vision examples under examples/:

- vision_cnn/app.aura: grayscale PGM ImageFolder dataset, a small CNN trained from random initialization, checkpoint persistence, and a base64 image prediction API.
- vision_transfer/app.aura: RGB PPM ImageFolder dataset, pretrained TorchVision ResNet18, an actual replacement classifier, a frozen feature extractor, checkpoint persistence, and the same prediction API contract.

The examples use Torch.rb and TorchVision directly. Torch.rb currently requires a Linux/macOS native toolchain and LibTorch; Windows users should use WSL2/Ubuntu or Docker. The transfer workflow loads official pretrained ResNet18 weights during training, replaces fc with a two-class head, freezes the feature extractor with the fc freeze target, and saves the complete state dictionary. Serving initializes the architecture without downloading pretrained weights and requires the trained checkpoint to exist.

Install the optional native ML dependencies in WSL2/Ubuntu or Linux (Ruby 3.3+ and CPU LibTorch 2.15.0 are required by the pinned Torch.rb stack):

    sudo apt-get update
    sudo apt-get install -y build-essential ca-certificates curl unzip libvips42t64
    cd "$HOME"
    curl -fsSL "https://download.pytorch.org/libtorch/cpu/libtorch-shared-with-deps-2.15.0%2Bcpu.zip" -o libtorch.zip
    unzip -q libtorch.zip
    rm libtorch.zip
    export LIBTORCH="$HOME/libtorch"
    export LD_LIBRARY_PATH="$LIBTORCH/lib:${LD_LIBRARY_PATH:-}"
    cd /path/to/aura-lang
    bundle config set --local with ml
    bundle config set build.torch-rb --with-torch-dir="$LIBTORCH"
    bundle install

Generate local deterministic image fixtures and run either training workflow:

    ruby examples/vision_workflows/generate_datasets.rb
    cd examples/vision_cnn
    bundle exec ruby ../../bin/aura train app.aura
    bundle exec ruby ../../bin/aura deploy app.aura
    docker build -t aura-vision-cnn .

The transfer example follows the same commands from examples/vision_transfer. The generated Docker build installs a pinned CPU LibTorch runtime and TorchVision, runs as an unprivileged user, excludes raw training data and .env secrets, and deliberately includes models/*.pth checkpoints.

The inference API accepts JSON with an image property containing strict base64-encoded PNG/JPEG/PGM/PPM bytes. For authenticated routes, supply Authorization: Bearer $AURA_API_TOKEN. An example request:

    image_base64=$(base64 -w0 data/test/horizontal/horizontal_000.pgm)
    curl -X POST http://localhost:3800/predict \
      -H 'Content-Type: application/json' \
      -H "Authorization: Bearer $AURA_API_TOKEN" \
      -d "{\"image\":\"$image_base64\"}"

Run the full real-Torch training, checkpoint reload, generated API, and Docker acceptance exercise for both apps:

    bundle exec ruby scripts/vision_e2e.rb

The existing Ruby CI workflow includes a native-ML job that installs CPU LibTorch and runs the same acceptance exercise. The fast default test suite remains independent of LibTorch.
