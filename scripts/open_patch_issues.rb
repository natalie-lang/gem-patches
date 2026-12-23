require 'json'
require 'open3'

def patch_issue(failure)
  name = failure.fetch('name')
  version = failure.fetch('version')
  release = "[#{name} #{version}](https://rubygems.org/gems/#{name}/versions/#{version})"
  if failure.key?('patch')
    title = "Review static file list for #{name} #{version}"
    body = "`#{failure.fetch('patch')}` applies cleanly to #{release}, but the watched files changed " \
           "since reviewed version `#{failure.fetch('reviewed_version')}`. CI left this release unverified."
    %w[added removed].each do |key|
      paths = failure.fetch(key)
      body << "\n\n### #{key.capitalize}\n"
      body << (paths.empty? ? 'None' : paths.map { |path| "- `#{path}`" }.join("\n"))
    end
  else
    title = "Update the Natalie patch for #{name} #{version}"
    body = "None of the existing patches applied to #{release}."
  end
  title << " (Natalie #{failure['natalie'].join(', ')})" if failure['natalie']
  [title, body]
end

return unless $PROGRAM_NAME == __FILE__

failures = JSON.parse(File.read(ARGV.fetch(0)))
exit if failures.empty?

repo = ENV.fetch('GITHUB_REPOSITORY')
log = "#{ENV.fetch('GITHUB_SERVER_URL')}/#{repo}/actions/runs/#{ENV.fetch('GITHUB_RUN_ID')}"
output, status = Open3.capture2('gh', 'api', '--paginate', "repos/#{repo}/issues?state=all&per_page=100", '--jq', '.[].title')
abort 'Could not list issues' unless status.success?
titles = output.lines(chomp: true)
failures.each do |failure|
  title, body = patch_issue(failure)
  next if titles.include?(title)

  system('gh', 'issue', 'create', '--repo', repo, '--title', title, '--body',
         "#{body}\n\nSee the [workflow log](#{log}) for patch output.", exception: true)
  titles << title
end
