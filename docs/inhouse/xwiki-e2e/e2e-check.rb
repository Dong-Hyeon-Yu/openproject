admin = User.find_by!(login: "admin")
User.current = admin
provider = Wikis::XWikiProvider.find_by!(name: ENV.fetch("PROVIDER_NAME", "XWiki e2e"))
work_package = WorkPackage.find(ENV.fetch("WORK_PACKAGE_ID"))
results = {}

def tree(nodes, depth = 0)
  nodes.flat_map do |node|
    children = node.children.respond_to?(:values) ? node.children.values : Array(node.children)
    ["#{'  ' * depth}#{node.type}:#{node.identifier} #{node.name}"] + tree(children, depth + 1)
  end
end

def record(results, name, result)
  result.either(
    ->(value) { results[name] = :ok; puts "OK   #{name}"; yield(value) if block_given? },
    ->(error) { results[name] = :failed; puts "FAIL #{name}: #{error.inspect[0, 400]}" }
  )
end

token = OAuthClientToken.exists?(user: admin, oauth_client: provider.oauth_client)
results["oauth token stored"] = token ? :ok : :failed
puts "#{token ? 'OK  ' : 'FAIL'} oauth token stored"

record(results, "browse wikis", Wikis::BrowsePagesService.new(provider:, user: admin).call(nil)) { puts tree(it) }

search = Wikis::PageSearchService.new(provider:, user: admin)
found = {}
{ "teama" => "Alpha", "teamb" => "Bravo" }.each do |wiki, query|
  record(results, "search #{wiki} (#{query})", search.search_pages(query)) do |nodes|
    puts tree(nodes)
    page = nodes.find { it.identifier == wiki }&.then { |w| Array(w.children.respond_to?(:values) ? w.children.values : w.children).first }
    found[wiki] = page&.identifier
    results["search #{wiki} (#{query})"] = :failed unless page
  end
end

creator = Wikis::CreatePageService.new(provider:, user: admin)
stamp = Time.now.utc.strftime("%H%M%S")
%w[teama teamb].each do |wiki|
  record(results, "create and link page in #{wiki}",
         creator.create_page_and_link(title: "E2E created #{wiki} #{stamp}", parent_identifier: wiki, parent_type: :wiki,
                                      linkable_type: "WorkPackage", linkable_id: work_package.id)) do |link|
    puts "     link id=#{link.id} identifier=#{link.identifier}"
  end
end

if found["teamb"]
  link = Wikis::RelationPageLinks::CreateService.new(user: admin)
                                                .call(provider_id: provider.id, linkable_type: "WorkPackage",
                                                      linkable_id: work_package.id, author_id: admin.id,
                                                      identifier: found["teamb"])
  results["link existing teamb page"] = link.success? ? :ok : :failed
  puts "#{link.success? ? 'OK  ' : 'FAIL'} link existing teamb page #{link.message unless link.success?}"
end

links = []
15.times do
  links = Wikis::PageLinkService.new.relation_page_links_for(provider:, linkable: work_package)
  break if links.all? { it.page_info_result.success? }

  sleep 2
end
links.each { |l| puts "     linked: #{l.page_info_result.either(->(p) { "#{p.title} #{p.href}" }, ->(e) { "unresolved #{e.inspect[0, 120]}" })}" }
results["linked pages resolve"] = links.any? && links.all? { it.page_info_result.success? } ? :ok : :failed
puts "#{results['linked pages resolve'] == :ok ? 'OK  ' : 'FAIL'} linked pages resolve (#{links.size})"

backlinks = Wikis::PageLinkService.new.referencing_wiki_page_references_for(linkable: work_package)
backlinks.each { |b| puts "     backlink: #{b.inspect[0, 200]}" }
if backlinks.any?
  results["backlinks from xwiki"] = :ok
  puts "OK   backlinks from xwiki (#{backlinks.size})"
else
  results["backlinks from xwiki"] = :gap
  puts "GAP  backlinks from xwiki: needs an XWiki connection for this OpenProject (OpenProjectConnectionClass, -ui package)"
end

puts
puts "SUMMARY #{results.count { |_, v| v == :ok }}/#{results.size} passed, #{results.count { |_, v| v == :gap }} known gap"
results.each { |name, state| puts "  #{state.to_s.upcase.ljust(6)} #{name}" }
exit(results.values.none?(:failed) ? 0 : 1)
