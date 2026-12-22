require 'digest'
require 'json'
require 'open-uri'
require 'open3'
require 'rubygems/package'
require 'time'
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

def patch_ranges(matches)
  matches
    .chunk { |_, filename| filename }
    .map do |filename, releases|
      first = releases.first.first
      last = releases.last.first
      versions = first == last ? ["= #{first}"] : [">= #{first}", "<= #{last}"]
      { 'file' => filename, 'versions' => versions }
    end
end

failures_file = File.expand_path(ARGV.fetch(0))
Dir.chdir(File.expand_path('..', __dir__)) do
  index = JSON.parse(File.read('index.json'))
  failures = []
  index.each do |name, entry|
    minimum = Gem::Version.new(entry.fetch('minimum_version'))
    patches = entry.fetch('patches')
    requirements = patches.to_h { |patch| [patch, Gem::Requirement.new(patch.fetch('versions'))] }
    candidates = patches.reverse.map { |patch| patch.fetch('file') }.uniq
    checked_through = entry['checked_through'] && Time.iso8601(entry['checked_through'])
    releases = JSON.parse(fetch("api/v1/versions/#{name}.json")).select do |release|
      release.fetch('platform') == 'ruby' &&
        !release.fetch('prerelease') &&
        Gem::Version.new(release.fetch('number')) >= minimum
    end
    next if releases.empty?

    checked_new_release = false
    matches = releases.sort_by { |release| Gem::Version.new(release.fetch('number')) }.map do |release|
      number = release.fetch('number')
      version = Gem::Version.new(number)
      mapped_patch = requirements.find { |_, requirement| requirement.satisfied_by?(version) }&.first
      if mapped_patch && checked_through && Time.iso8601(release.fetch('created_at')) <= checked_through
        next [number, mapped_patch.fetch('file')]
      end

      checked_new_release = true
      ordered_candidates = mapped_patch ? [mapped_patch.fetch('file'), *candidates].uniq : candidates
      filename = check_release(name, release, ordered_candidates)
      failures << { name: name, version: number } unless filename
      [number, filename]
    end

    if checked_new_release
      entry['patches'] = patch_ranges(matches)
      entry['checked_through'] = releases.map { |release| release.fetch('created_at') }.max_by { |date| Time.iso8601(date) }
    end
  end

  File.write(failures_file, JSON.generate(failures))
  File.write('index.json', JSON.pretty_generate(index) + "\n")
end
