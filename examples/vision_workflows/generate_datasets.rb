# frozen_string_literal: true

# Deterministic PGM/PPM ImageFolder fixtures for the Aura real-Torch exercise.
require "fileutils"

module AuraVisionFixtures
  module_function

  def write_pgm(path, orientation:, seed:)
    width = height = 28
    pixels = Array.new(width * height) do |index|
      x = index % width
      y = index / width
      background = ((x * 3 + y * 5 + seed * 7) % 17)
      stripe = if orientation == :horizontal
                 (y >= 10 + seed % 3 && y <= 16 + seed % 3)
               else
                 (x >= 10 + seed % 3 && x <= 16 + seed % 3)
               end
      stripe ? 235 : background
    end
    File.binwrite(path, "P5\n#{width} #{height}\n255\n".b + pixels.pack("C*"))
  end

  def write_ppm(path, color:, seed:)
    width = height = 64
    pixels = String.new(capacity: width * height * 3, encoding: Encoding::BINARY)
    height.times do |y|
      width.times do |x|
        noise = (x * 7 + y * 11 + seed * 13) % 9
        rgb = color == :red ? [215 + noise, 12 + noise, 8 + noise] : [8 + noise, 205 + noise, 14 + noise]
        pixels << rgb.pack("C*")
      end
    end
    File.binwrite(path, "P6\n#{width} #{height}\n255\n".b + pixels)
  end

  def make_split(root, split, classes, count, seed_offset: 0)
    classes.each do |label, writer|
      directory = File.join(root, split, label.to_s)
      FileUtils.mkdir_p(directory)
      count.times do |i|
        seed = i + seed_offset
        extension = writer == :pgm ? "pgm" : "ppm"
        path = File.join(directory, format("%s_%03d.%s", label, i, extension))
        writer == :pgm ? write_pgm(path, orientation: label, seed: seed) : write_ppm(path, color: label, seed: seed)
      end
    end
  end

  def generate(root)
    cnn = File.join(root, "vision_cnn", "data")
    transfer = File.join(root, "vision_transfer", "data")
    FileUtils.rm_rf(cnn)
    FileUtils.rm_rf(transfer)
    make_split(cnn, "train", { horizontal: :pgm, vertical: :pgm }, 24)
    make_split(cnn, "test", { horizontal: :pgm, vertical: :pgm }, 6, seed_offset: 100)
    make_split(transfer, "train", { green: :ppm, red: :ppm }, 24)
    make_split(transfer, "test", { green: :ppm, red: :ppm }, 6, seed_offset: 100)
  end
end

if $PROGRAM_NAME == __FILE__
  root = File.expand_path("..", __dir__)
  AuraVisionFixtures.generate(root)
  puts "Created grayscale PGM and RGB PPM ImageFolder fixtures under examples/."
end
