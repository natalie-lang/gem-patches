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

def with_sources(name, release)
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

    yield sources
  end
end

def watched_files(sources, watch)
  Dir.glob(watch.fetch('globs'), base: sources).uniq.sort.select do |path|
    File.file?(File.join(sources, path))
  end
end

def check_release(name, release, candidates, watches, baselines)
  full_name = "#{name}-#{release.fetch('number')}"
  with_sources(name, release) do |sources|
    matched = candidates.find do |filename|
      patch = File.expand_path(File.join('patches', filename))
      output, status = Open3.capture2e('patch', '-u', '-f', '-F', '0', '-p1', '--dry-run', '-i', patch, chdir: sources)
      abort "Could not check #{filename} against #{full_name}:\n#{output}" unless [0, 1].include?(status.exitstatus)
      puts "#{full_name} with #{filename}:\n#{output}"
      status.success?
    end
    check_watched_files(matched, sources, watches[matched], baselines)
  end
end

def check_watched_files(filename, sources, watch, baselines)
  return filename unless watch

  before = baselines[watch]
  after = watched_files(sources, watch)
  return filename if before == after

  review = { patch: filename, reviewed_version: watch.fetch('reviewed_version'),
             added: after - before, removed: before - after }
  [nil, review]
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

# Intersect RubyGems bounds. A single remaining endpoint must satisfy
# every operator, including strict bounds and exclusions.
def overlap?(left, right)
  requirements = [left, right].map { |value| Gem::Requirement.new(value) }
  lower = []
  upper = []
  requirements.each do |requirement|
    requirement.requirements.each do |operator, version|
      lower << version if %w[= > >= ~>].include?(operator)
      upper << version if %w[= < <=].include?(operator)
      upper << version.bump if operator == '~>'
    end
  end
  return true if lower.empty? || upper.empty? || lower.max < upper.min

  lower.max == upper.min && requirements.all? { |requirement| requirement.satisfied_by?(lower.max) }
end

def validate_patches(name, patches)
  patches.each do |patch|
    Gem::Requirement.new(patch.fetch('versions'))
    if patch.key?('watch_files')
      watch = patch.fetch('watch_files')
      globs = watch.fetch('globs')
      valid = globs.is_a?(Array) && !globs.empty? && globs.all? do |glob|
        glob.is_a?(String) && !glob.empty? && !glob.start_with?('/') && !glob.split('/').include?('..')
      end
      unless valid
        raise "Expected relative watch_files globs for #{name}"
      end
      version = watch.fetch('reviewed_version')
      raise "Invalid reviewed version for #{name}" unless version.is_a?(String) && !version.empty?
      Gem::Version.new(version)
    end
    %w[natalie possible_versions].each do |key|
      next unless patch.key?(key)

      constraints = patch.fetch(key)
      unless constraints.is_a?(Array) && !constraints.empty? && constraints.all? { |c| c.is_a?(String) }
        raise "Expected #{key} requirements for #{name}"
      end
      Gem::Requirement.new(constraints)
    end
  end
  patches.combination(2) do |a, b|
    next unless overlap?(a['natalie'], b['natalie'])

    if a['file'] == b['file'] && a['watch_files'] != b['watch_files']
      raise "Inconsistent watch_files for #{a['file']}"
    end

    fallback_conflict = a['file'] != b['file'] && a['possible_versions'] && b['possible_versions'] &&
      overlap?(a['possible_versions'], b['possible_versions'])
    next unless fallback_conflict || overlap?(a['versions'], b['versions'])

    raise "Ambiguous patches for #{name}: #{a} and #{b}"
  end
end

def update_patches(name, entry, releases, failures)
  patches = entry.fetch('patches')
  validate_patches(name, patches)
  checked_through = entry['checked_through'] && Time.iso8601(entry['checked_through'])
  releases = releases.sort_by { |release| Gem::Version.new(release.fetch('number')) }
  checked_new_release = false
  updated = patches.group_by { |patch| patch['natalie'] }.flat_map do |natalie, group|
    requirements = group.to_h { |patch| [patch, Gem::Requirement.new(patch.fetch('versions'))] }
    candidates = group.reverse.map { |patch| patch.fetch('file') }.uniq
    watches = group.to_h { |patch| [patch.fetch('file'), patch['watch_files']] }
    matches = releases.map do |release|
      number = release.fetch('number')
      version = Gem::Version.new(number)
      mapped_patch = requirements.find { |_, requirement| requirement.satisfied_by?(version) }&.first
      if mapped_patch && checked_through && Time.iso8601(release.fetch('created_at')) <= checked_through
        next [number, mapped_patch.fetch('file')]
      end

      checked_new_release = true
      ordered_candidates = mapped_patch ? [mapped_patch.fetch('file'), *candidates].uniq : candidates
      filename, review = yield release, ordered_candidates, watches
      failures << { name: name, version: number, natalie: natalie }.merge(review || {}) unless filename
      [number, filename]
    end

    ranges = patch_ranges(matches)
    ranges.each do |patch|
      patch['natalie'] = natalie if natalie
      watch = watches[patch.fetch('file')]
      patch['watch_files'] = watch if watch
    end
    watches.each do |file, watch|
      raise "Cannot preserve watch_files for #{file}" if watch && ranges.none? { |range| range['file'] == file }
    end
    # A backport can split a file's verified range. Keep its fallback
    # on one entry, independent of how many ranges now refer to it.
    group.each do |patch|
      next unless patch.key?('possible_versions')

      target = ranges.reverse.find { |range| range['file'] == patch['file'] }
      raise "Cannot preserve fallback for #{patch['file']}" unless target
      if target.key?('possible_versions') && target['possible_versions'] != patch['possible_versions']
        raise "Conflicting fallbacks for #{patch['file']}"
      end
      target['possible_versions'] = patch['possible_versions']
    end
    ranges
  end

  return unless checked_new_release

  validate_patches(name, updated)
  entry['patches'] = updated
  entry['checked_through'] = releases.map { |release| release.fetch('created_at') }.max_by { |date| Time.iso8601(date) }
end

return unless $PROGRAM_NAME == __FILE__

failures_file = File.expand_path(ARGV.fetch(0))
Dir.chdir(File.expand_path('..', __dir__)) do
  index = JSON.parse(File.read('index.json'))
  failures = []
  index.each do |name, entry|
    minimum = Gem::Version.new(entry.fetch('minimum_version'))
    releases = JSON.parse(fetch("api/v1/versions/#{name}.json")).select do |release|
      release.fetch('platform') == 'ruby' &&
        !release.fetch('prerelease') &&
        Gem::Version.new(release.fetch('number')) >= minimum
    end
    next if releases.empty?

    by_number = releases.to_h { |release| [release.fetch('number'), release] }
    baselines = Hash.new do |cache, watch|
      reviewed = by_number.fetch(watch.fetch('reviewed_version'))
      cache[watch] = with_sources(name, reviewed) { |sources| watched_files(sources, watch) }
      raise "No reviewed files for #{name}: #{watch}" if cache[watch].empty?
      cache[watch]
    end
    update_patches(name, entry, releases, failures) do |release, candidates, watches|
      check_release(name, release, candidates, watches, baselines)
    end
  end

  File.write(failures_file, JSON.generate(failures))
  File.write('index.json', JSON.pretty_generate(index) + "\n")
end
