require_relative 'check_patches'

index = JSON.parse(File.read(File.expand_path('../index.json', __dir__)))
index.each { |name, entry| validate_patches(name, entry.fetch('patches')) }

def patch(file, natalie = nil)
  entry = { 'file' => file, 'versions' => ['= 1.0'] }
  entry['natalie'] = natalie if natalie
  entry
end

old = patch('old.patch', ['< 0.2'])
current = patch('current.patch', ['>= 0.2', '< 1'])
entry = { 'patches' => [old, current], 'checked_through' => '2026-01-01T00:00:00Z' }
releases = %w[1.0 1.1 1.2].map.with_index do |number, i|
  { 'number' => number, 'created_at' => "2026-01-0#{i + 1}T00:00:00Z" }
end
failures = []
update_patches('example', entry, releases, failures) do |release, candidates|
  raise 'Rechecked a known release' if release['number'] == '1.0'
  raise 'Mixed Natalie versions' unless candidates.size == 1
  candidates.first unless candidates.first == 'old.patch' && release['number'] == '1.1'
end
expected = [
  old,
  old.merge('versions' => ['= 1.2']),
  current.merge('versions' => ['>= 1.0', '<= 1.2'])
]
raise entry.inspect unless entry['patches'] == expected
raise failures.inspect unless failures == [{ name: 'example', version: '1.1', natalie: ['< 0.2'] }]

unrestricted = { 'patches' => [patch('all.patch')] }
update_patches('example', unrestricted, releases, []) { |_, candidates| candidates.first }
raise 'Added a constraint' if unrestricted['patches'].first.key?('natalie')

begin
  validate_patches('example', [old, patch('other.patch', ['~> 0.1'])])
  raise 'Accepted overlapping constraints'
rescue RuntimeError => error
  raise unless error.message.start_with?('Ambiguous patches')
end

fallback = old.merge('possible_versions' => ['>= 1.0'])
specific = patch('specific.patch', ['< 0.2']).merge('versions' => ['= 1.1'])
entry = { 'patches' => [fallback, specific] }
update_patches('example', entry, releases, []) do |release, candidates|
  release['number'] == '1.1' ? candidates.first : 'old.patch'
end
expected = [old, specific, fallback.merge('versions' => ['= 1.2'])]
raise entry.inspect unless entry['patches'] == expected

begin
  validate_patches('example', [fallback, specific.merge('possible_versions' => ['>= 1.1'])])
  raise 'Accepted ambiguous fallback'
rescue RuntimeError => error
  raise unless error.message.start_with?('Ambiguous patches')
end
