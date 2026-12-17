# frozen_string_literal: true

require_relative "../../spec_helper"

RSpec.describe LdapDepartments::SynchronizeAttributeTreeService,
               "with actual concurrent LDAP reconciliation",
               use_transactional_fixtures: false do
  include_context "with real database commits"

  it "preserves login membership created after the full-tree snapshot" do
    ldap = create(:ldap_auth_source,
                  base_dn: "dc=example,dc=com",
                  attr_login: "uid",
                  filter_string: "(objectClass=person)")
    tree = create(:ldap_synchronized_tree,
                  ldap_auth_source: ldap,
                  base_dn: "dc=example,dc=com",
                  source_type: :user_attribute,
                  department_name_attribute: "department",
                  name_prefix: "[부서] ")
    user = create(:user, login: "jdoe", ldap_auth_source: ldap)
    tree_service = described_class.new(tree)
    snapshot_started = Queue.new
    release_prune = Queue.new
    login_finished = Queue.new

    allow(tree_service).to receive(:department_values).and_wrap_original do |method, *args|
      method.call(*args).tap do
        snapshot_started << true
        release_prune.pop
      end
    end

    connection = instance_double(Net::LDAP)
    allow(ldap).to receive(:with_connection).and_yield(connection)
    allow(connection).to receive(:search) { |**_options, &_block| }

    full_tree = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        tree_service.call
      end
    end
    login = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        entry = Net::LDAP::Entry.new("uid=jdoe,dc=example,dc=com")
        entry[:uid] = ["jdoe"]
        entry[:department] = ["Fresh"]
        allow(connection).to receive(:search) { |**_options, &block| block.call(entry) }
        LdapDepartments::SynchronizeUserService.new(user).call
        login_finished << true
      end
    end

    Timeout.timeout(10) { snapshot_started.pop }
    begin
      Timeout.timeout(1) { login_finished.pop }
    rescue Timeout::Error
      nil
    end
    release_prune << true
    Timeout.timeout(10) { expect(full_tree.value).to be_success }

    sync = tree.synchronized_departments.find_by!(source_key: "fresh")
    expect(sync.group.reload.users).to contain_exactly(user)
    expect(sync.users.where(user:)).to exist
    Timeout.timeout(10) { expect(login_finished.pop).to be_success }
    Timeout.timeout(10) { expect(login.value).to be_success }
  ensure
    release_prune << true if release_prune
    [full_tree, login].compact.each do |thread|
      thread.join(10) unless thread.join(0.1)
      thread.kill if thread.alive?
    end
  end
end
