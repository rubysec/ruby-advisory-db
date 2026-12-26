require 'yaml'

begin
  require 'rspec/core/rake_task'
rescue LoadError
  warn "Warning: RSpec is not installed. Please run `gem install rspec` to install RSpec."
end

if defined?(RSpec::Core::RakeTask)
  namespace :lint do
    desc "Lint reports (excluding schema validation)"
    RSpec::Core::RakeTask.new(:yaml) do |t|
      t.exclude_pattern = 'spec/schema_validation_spec.rb'
    end

    desc "Validate report schema"
    RSpec::Core::RakeTask.new(:schema) do |t|
      t.pattern = 'spec/schema_validation_spec.rb'
    end
  end

  desc "Run all linting tasks"
  task :lint    => [ 'lint:schema', 'lint:yaml', :yamllint ]

  desc "Run yamllint command on all 'gems/*/*.yml' and 'rubies/*/*.yml' files"
  task :yamllint do
    abort "yamllint is not installed. Install it with: pip install yamllint" \
      unless system("which yamllint > /dev/null 2>&1")

    sh "yamllint gems rubies"
  end

  task :default => [ :lint ]
end

desc "Sync GitHub RubyGem Advisories into this project"
task :sync_github_advisories, [:url_file, :gem_name] do |_, args|
  require_relative "lib/github_advisory_sync"

  advisory_urls = nil

  if args[:url_file]
    url_file = args[:url_file]

    abort "File not found: #{url_file}" unless File.file?(url_file)

    advisory_urls = File.readlines(url_file, chomp: true)
                        .map(&:strip)
                        .reject { |line| line.empty? || line.start_with?('#') }
                        .uniq
  end

  GitHub::GitHubAdvisorySync.sync(
    gem_name: args[:gem_name],
    advisory_urls: advisory_urls
  )

  sh "bash lib/rad-ignores.sh"
end
