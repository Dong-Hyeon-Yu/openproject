# frozen_string_literal: true

require_relative "../../spec_helper"

RSpec.describe LdapDepartments::SynchronizeAttributeTreeService,
               "with actual concurrent LDAP reconciliation",
               use_transactional_fixtures: false do
  include_context "with real database commits"

  let(:ldap) do
    create(:ldap_auth_source,
           base_dn: "dc=example,dc=com",
           attr_login: "uid",
           filter_string: "(objectClass=person)")
  end
  let(:tree) do
    create(:ldap_synchronized_tree,
           ldap_auth_source: ldap,
           base_dn: "dc=example,dc=com",
           source_type: :user_attribute,
           department_name_attribute: "department",
           name_prefix: "[부서] ")
  end
  let(:user) { create(:user, login: "jdoe", ldap_auth_source: ldap) }
  let(:tree_service) { described_class.new(tree) }
  let(:connection) { instance_double(Net::LDAP) }

  it "does not block login during the full-tree synchronization and reconciles on the next run" do
    full_tree_result, login_result, login_finished_during_lock = run_concurrent_reconciliation
    expect(full_tree_result).to be_success
    expect(login_result).to be_failure
    expect(login_result.message).to include("currently running")
    expect(login_finished_during_lock).to be(true)
    expect(tree.synchronized_departments).to be_empty

    allow(tree_service).to receive(:department_values).and_return(["Fresh"])
    allow(described_class).to receive(:new).with(tree).and_return(tree_service)
    LdapDepartments::SynchronizationService.synchronize_tree(tree)

    sync = tree.synchronized_departments.find_by!(source_key: "fresh")

    expect(sync.group.reload.users).to contain_exactly(user)
    expect(sync.reload.users.where(user:)).to exist
  end

  def run_concurrent_reconciliation
    snapshot_started = Queue.new
    release_prune = Queue.new
    login_finished = Concurrent::Event.new
    full_tree = run_full_tree_sync(snapshot_started, release_prune)
    login = run_login_sync(login_finished)
    Timeout.timeout(10) { snapshot_started.pop }
    login_finished_during_lock = login_finished.wait(1)
    release_prune << true
    [Timeout.timeout(10) { full_tree.value }, Timeout.timeout(10) { login.value }, login_finished_during_lock]
  ensure
    release_prune << true if release_prune
    [full_tree, login].compact.each do |thread|
      thread.join(10) unless thread.join(0.1)
      thread.kill if thread.alive?
    end
  end

  def run_full_tree_sync(snapshot_started, release_prune)
    allow(tree_service).to receive(:department_values).and_wrap_original do |method, *args|
      method.call(*args).tap do
        snapshot_started << true
        release_prune.pop
      end
    end
    allow(ldap).to receive(:with_connection).and_yield(connection)
    allow(connection).to receive(:search).and_return(nil)

    Thread.new do
      ActiveRecord::Base.connection_pool.with_connection { tree_service.call }
    end
  end

  def run_login_sync(finished)
    Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        entry = Net::LDAP::Entry.new("uid=jdoe,dc=example,dc=com")
        entry[:uid] = ["jdoe"]
        entry[:department] = ["Fresh"]
        allow(connection).to receive(:search) { |**_options, &block| block.call(entry) }
        result = LdapDepartments::SynchronizeUserService.new(user).call
        finished.set
        result
      end
    end
  end
end
