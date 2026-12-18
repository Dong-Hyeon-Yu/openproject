# frozen_string_literal: true

#-- copyright
# OpenProject is an open source project management software.
# Copyright (C) the OpenProject GmbH
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License version 3.
#
# OpenProject is a fork of ChiliProject, which is a fork of Redmine. The copyright follows:
# Copyright (C) 2006-2013 Jean-Philippe Lang
# Copyright (C) 2010-2013 the ChiliProject Team
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program. If not, see <https://www.gnu.org/licenses/>.
#
# See COPYRIGHT and LICENSE files for more details.
#++

require_relative "../../spec_helper"

RSpec.describe LdapDepartments::SynchronizeMembersService, "department failure isolation" do
  let(:ldap_auth_source) do
    create(:ldap_auth_source,
           base_dn: "dc=example,dc=com",
           attr_login: "uid",
           attr_firstname: "givenName",
           attr_lastname: "sn",
           attr_mail: "mail")
  end
  let(:tree) do
    create(:ldap_synchronized_tree,
           ldap_auth_source:,
           base_dn: "dc=example,dc=com",
           sync_users: false)
  end
  let(:frontend) { create(:department, lastname: "Frontend") }
  let(:backend) { create(:department, lastname: "Backend") }
  let!(:frontend_sync) do
    create(:ldap_synchronized_department,
           synchronized_tree: tree, group: frontend,
           dn: "ou=Frontend,ou=IT,dc=example,dc=com")
  end
  let!(:backend_sync) do
    create(:ldap_synchronized_department,
           synchronized_tree: tree, group: backend,
           dn: "ou=Backend,ou=IT,dc=example,dc=com")
  end
  let(:search) { create(:department, lastname: "Search") }
  let(:search_sync) do
    create(:ldap_synchronized_department,
           synchronized_tree: tree, group: search,
           dn: "ou=Search,ou=IT,dc=example,dc=com")
  end
  let(:jdoe) { create(:user, login: "jdoe", ldap_auth_source:) }
  let(:bsmith) { create(:user, login: "bsmith", ldap_auth_source:) }
  let(:injected_failures) { {} }
  let(:user_entries) { [] }

  def user_entry(name, uid)
    entry = Net::LDAP::Entry.new("cn=#{name},ou=#{name},ou=IT,dc=example,dc=com")
    entry[:objectClass] = ["person"]
    entry[:uid] = [uid]
    entry[:givenName] = [name]
    entry[:sn] = ["Surname"]
    entry[:mail] = ["#{uid}@example.com"]
    entry
  end

  def synchronize
    described_class.new(tree).call
  end

  def fail_updates(failures)
    injected_failures.merge!(failures)
    allow(Groups::UpdateService).to receive(:new).and_wrap_original do |original, **arguments|
      update = original.call(**arguments)
      action, message = injected_failures[arguments[:model].id]
      allow(update).to receive(:call).with(action).and_return(ServiceResult.failure(message:)) if action
      update
    end
  end

  def restore_updates
    injected_failures.clear
  end

  before do
    connection = instance_double(Net::LDAP)
    allow(ldap_auth_source).to receive(:with_connection).and_yield(connection)
    allow(connection).to receive(:search) { |**_options, &block| user_entries.each(&block) }
    allow(tree).to receive(:ldap_auth_source).and_return(ldap_auth_source)
  end

  it "accumulates addition failures, commits later departments, and succeeds on exact retry" do
    search_sync
    msmit = create(:user, login: "msmit", ldap_auth_source:)
    user_entries.replace([user_entry("Frontend", "jdoe"), user_entry("Backend", "bsmith"),
                          user_entry("Search", "msmit")])
    fail_updates(frontend.id => [{ add_user_ids: [jdoe.id] }, "frontend addition failure"],
                 backend.id => [{ add_user_ids: [bsmith.id] }, "backend addition failure"])
    allow(Rails.logger).to receive(:error).and_call_original

    result = synchronize

    expect(result).to be_failure
    expect(result.message).to include("frontend addition failure", "backend addition failure")
    expect(frontend.users).not_to include(jdoe)
    expect(backend.users).not_to include(bsmith)
    expect(search.users).to contain_exactly(msmit)
    expect(LdapDepartments::Membership.where(synchronized_department: search_sync, user: msmit)).to exist
    expect([frontend_sync.reload.users_count, backend_sync.reload.users_count, search_sync.reload.users_count])
      .to eq([0, 0, 1])
    expect(Rails.logger).to have_received(:error).with(/frontend addition failure.*backend addition failure/)

    restore_updates
    expect(synchronize).to be_success
    expect(frontend.reload.users).to contain_exactly(jdoe)
    expect(backend.reload.users).to contain_exactly(bsmith)
    expect(search.reload.users).to contain_exactly(msmit)
    expect([frontend_sync.reload.users_count, backend_sync.reload.users_count, search_sync.reload.users_count])
      .to eq([1, 1, 1])
  end

  it "isolates a removal failure, resets later counters, and succeeds on exact retry" do
    jdoe
    bsmith
    user_entries.replace([user_entry("Frontend", "jdoe"), user_entry("Backend", "bsmith")])
    expect(synchronize).to be_success
    expect(LdapDepartments::Membership.where(user: [jdoe, bsmith]).count).to eq(2)
    user_entries.clear
    fail_updates(frontend.id => [{ remove_user_ids: [jdoe.id] }, "frontend removal failure"])

    result = synchronize
    expect(result).to be_failure
    expect(result.message).to include("frontend removal failure")
    expect(frontend.users).to contain_exactly(jdoe)
    expect(backend.users).not_to include(bsmith)
    expect([frontend_sync.reload.users_count, backend_sync.reload.users_count]).to eq([1, 0])

    restore_updates
    expect(synchronize).to be_success
    expect(frontend.reload.users).not_to include(jdoe)
    expect(backend.reload.users).not_to include(bsmith)
    expect([frontend_sync.reload.users_count, backend_sync.reload.users_count]).to eq([0, 0])
  end
end
