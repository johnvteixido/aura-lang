source "https://rubygems.org"

gemspec

# Torch.rb, TorchVision, and LibTorch are only needed to train/run vision models.
# They live in an optional group so the compiler and fast CI suite work without
# native ML libraries. Enable them when you want to run vision models:
#   bundle config set --local with ml && bundle install
group :ml, optional: true do
  gem "torch-rb", "~> 0.27.0"
  gem "torchvision", "~> 0.5.1"
end

group :development, :test do
  gem "pry",      "~> 0.14"
  gem "rerun",    "~> 0.14"
  gem "minitest", "~> 6.0"
  gem "rake",     "~> 13.0"
end
