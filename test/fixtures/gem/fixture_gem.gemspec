require_relative "lib/fixture_gem/version"

Gem::Specification.new do |spec|
  spec.name = "fixture_gem"
  spec.version = FixtureGem::VERSION
  spec.authors = ["andrewmcodes"]
  spec.summary = "Test fixture for the Ruby gem release workflow. Never published."
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"
  spec.files = Dir["lib/**/*.rb"]
end
