require 'digest'
require 'json'
require 'open-uri'
require 'open3'
require 'rubygems/package'
require 'tmpdir'

def fetch(path)
  URI.open("https://rubygems.org/#{path}", 'rb', open_timeout: 10, read_timeout: 30, &:read)
end

def check_release(name, release, candidates)
  full_name = "#{name}-#{release.fetch('number')}"
  Dir.mktmpdir('natalie-gem-patch-') do |directory|
    package = fetch("downloads/#{full_name}.gem")
    unless Digest::SHA256.hexdigest(package) == release.fetch('sha')
      abort "RubyGems checksum mismatch for #{full_name}"
    end

    gem_file = File.join(directory, "#{full_name}.gem")
    sources = File.join(directory, 'sources')
    File.binwrite(gem_file, package)
    Gem::Package.new(gem_file).extract_files(sources)

    candidates.find do |filename|
      patch = File.expand_path(File.join('patches', filename))
      output, status = Open3.capture2e('patch', '-u', '-f', '-F', '0', '-p1', '--dry-run', '-i', patch, chdir: sources)
      abort "Could not check #{filename} against #{full_name}:\n#{output}" unless [0, 1].include?(status.exitstatus)
      puts "#{full_name} with #{filename}:\n#{output}"
      status.success?
    end
  end
end

failures_file = File.expand_path(ARGV.fetch(0))
Dir.chdir(File.expand_path('..', __dir__)) do
  index = JSON.parse(File.read('index.json'))
  failures = []
  index.each do |name, entry|
    minimum = Gem::Version.new(entry.fetch('minimum_version'))
    versions = entry.fetch('versions')
    # Only try patches already associated with this gem. Keep that order stable
    # throughout the run, even as new releases get mapped.
    candidates = versions.sort_by { |version, _| Gem::Version.new(version) }.reverse.map(&:last).uniq
    versions_api = JSON.parse(fetch("api/v1/versions/#{name}.json"))
    versions_api.each do |release|
      next unless release.fetch('platform') == 'ruby' && !release.fetch('prerelease')

      version = release.fetch('number')
      next if versions.key?(version) || Gem::Version.new(version) < minimum

      filename = check_release(name, release, candidates)
      if filename
        versions[version] = filename
      else
        failures << { name: name, version: version }
      end
    end
    entry['versions'] = versions.sort_by { |version, _| Gem::Version.new(version) }.to_h
  end

  File.write(failures_file, JSON.generate(failures))
  File.write('index.json', JSON.pretty_generate(index) + "\n")
end
