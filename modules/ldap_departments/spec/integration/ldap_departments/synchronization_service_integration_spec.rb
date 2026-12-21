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
require "ladle"

RSpec.describe LdapDepartments::SynchronizationService, "attribute department integration",
               :aggregate_failures, with_ee: %i[ldap_groups] do
  let(:ldap_server) do
    Ladle::Server.new(
      quiet: true,
      port: ParallelHelper.port_for_ldap.to_s,
      domain: "dc=example,dc=com",
      ldif: Rails.root.join("spec/fixtures/ldap/departments.ldif")
    ).start
  end
  let(:employee) do
    ldap_source("employees", "ou=employees,dc=example,dc=com", onthefly_register: true)
  end
  let(:partner) do
    ldap_source("partners", "ou=partners,dc=example,dc=com", onthefly_register: true)
  end
  let(:groups) { ldap_source("teams", "dc=example,dc=com", onthefly_register: false) }
  let(:reader) { Role.find_by(name: "Reader") || create(:project_role, name: "Reader", permissions: [:view_project]) }
  let!(:employee_tree) { department_tree(employee) }
  let!(:partner_tree) { department_tree(partner) }

  before do
    ldap_server
    employee_tree
    partner_tree
  end

  after do
    connection = Net::LDAP.new(
      host: "127.0.0.1",
      port: ParallelHelper.port_for_ldap.to_s,
      auth: { method: :simple, username: "uid=admin,ou=system", password: "secret" }
    )
    result = connection.replace_attribute("uid=jdoe,ou=employees,dc=example,dc=com", :department, "Platform")
    raise "Failed to restore the LDAP department fixture" unless result
  ensure
    ldap_server&.stop
  end

  def ldap_source(name, base_dn, onthefly_register:)
    create(:ldap_auth_source,
           name:,
           port: ParallelHelper.port_for_ldap.to_s,
           account: "uid=admin,ou=system",
           account_password: "secret",
           base_dn:,
           onthefly_register:,
           filter_string: "(objectClass=person)",
           attr_login: "uid",
           attr_firstname: "givenName",
           attr_lastname: "sn",
           attr_mail: "mail")
  end

  def department_tree(ldap_auth_source)
    create(:ldap_synchronized_tree,
           name: "AD department",
           ldap_auth_source:,
           base_dn: ldap_auth_source.base_dn,
           source_type: :user_attribute,
           user_filter_string: ldap_auth_source.filter_string,
           department_name_attribute: "department",
           name_prefix: "[부서] ")
  end

  def login(ldap_auth_source, login)
    user = ldap_auth_source.authenticate(login, "secret")
    expect(user).to be_persisted
    OpenProject::Hook.call_hook(:user_logged_in, { user: })
    user.reload
  end

  def users_with_teams
    users = %w[jdoe bsmith hwest kchoi bblank].map { |login| login(employee, login) }
    users << login(partner, "psmith")
    create(:ldap_synchronized_filter,
           name: "teams",
           ldap_auth_source: groups,
           base_dn: "ou=teams,dc=example,dc=com",
           filter_string: "(&(objectClass=groupOfNames)(description=*))",
           group_name_attribute: "description",
           sync_users: false)
    LdapGroups::SynchronizationService.synchronize!
    users
  end

  def reader_membership(user)
    reader = Role.find_by(name: "Reader") || create(:project_role, name: "Reader", permissions: [:view_project])
    create(:member, principal: user, project: create(:project), roles: [reader])
  end

  def assert_completed_move(user, member, team_filter, source, target)
    expect(source.users.reload.where(user:)).to be_empty
    expect(target.users.reload.where(user:).pluck(:user_id)).to contain_exactly(user.id)
    expect(source.group.reload.users).not_to include(user)
    expect(target.group.reload.users).to include(user)
    expect(source.users_count).to eq(source.users.size)
    expect(target.users_count).to eq(target.users.size)
    expect(member.reload.roles).to contain_exactly(reader)
    expect(team_filter.reload).to be_present

    expect { described_class.synchronize! }
      .to not_change(LdapDepartments::Membership, :count)
      .and not_change(GroupUser, :count)
  end

  def fail_target_addition(target, user)
    update_service = Groups::UpdateService.method(:new)
    allow(Groups::UpdateService).to receive(:new) do |**arguments|
      update = update_service.call(**arguments)
      if arguments[:model].id == target.group_id
        failure = ServiceResult.failure(message: "injected target addition failure")
        allow(update).to receive(:call).with(add_user_ids: [user.id]).and_return(failure)
      end
      update
    end
  end

  def synchronization_snapshot(user, team_filter, member)
    {
      groups: Group.order(:id).pluck(:id, :lastname),
      user_groups: GroupUser.where(user:).order(:id).pluck(:id, :group_id, :user_id),
      tracking: LdapDepartments::Membership.where(user:).order(:id).pluck(:id, :synchronized_department_id, :user_id),
      team: team_filter.reload.attributes.slice("id", "ldap_auth_source_id", "base_dn",
                                                "filter_string", "group_name_attribute"),
      team_tracking: LdapGroups::Membership.order(:id).pluck(:id, :group_id, :user_id),
      counters: LdapDepartments::SynchronizedDepartment.order(:id).pluck(:id, :users_count),
      roles: member.reload.member_roles.order(:id).pluck(:id, :role_id)
    }
  end

  it "creates departments and teams without assigning privileges" do
    users = users_with_teams
    partners = users.last
    platform = Group.organizational_units.find_by!(lastname: "[부서] Platform")

    expect(users).to all(have_attributes(admin: false))
    expect(Member.where(principal: users)).to be_empty
    expect(Member.where(principal: Group.organizational_units)).to be_empty
    expect(Group.organizational_units.pluck(:lastname))
      .to contain_exactly("[부서] Platform", "[부서] Search", "[부서] 연구개발")
    expect(platform.users).to contain_exactly(users.first, users.third, partners)
    expect(LdapGroups::Membership.count).to eq(4)
    expect(Member.where(principal: users)).to be_empty
  end

  it "preserves teams and Reader through department moves and repeated logins" do
    jdoe = users_with_teams.first
    member = reader_membership(jdoe)
    platform = Group.organizational_units.find_by!(lastname: "[부서] Platform")
    shared_team = Group.not_organizational_units.find_by!(lastname: "Shared Team")
    source_group_ids = jdoe.group_ids

    employee.with_connection do |connection|
      expect(connection.replace_attribute("uid=jdoe,ou=employees,dc=example,dc=com", :department,
                                          "연구개발")).to be(true)
    end
    jdoe = login(employee, "jdoe")
    research = Group.organizational_units.find_by!(lastname: "[부서] 연구개발")

    expect(platform.reload.users).not_to include(jdoe)
    expect(research.users).to include(jdoe)
    expect(jdoe.group_ids).to match_array(source_group_ids + [research.id] - [platform.id])
    expect(shared_team.reload.users).to include(jdoe)
    expect(member.reload.roles).to contain_exactly(reader)
    expect { login(employee, "jdoe") }
      .to not_change(Group, :count)
      .and not_change(LdapDepartments::Membership, :count)
      .and not_change(GroupUser, :count)
    expect(member.reload.roles).to contain_exactly(reader)
  end

  it "relocates an untracked department on login while preserving teams and roles" do
    jdoe = users_with_teams.first
    member = reader_membership(jdoe)
    team_filter = LdapGroups::SynchronizedFilter.find_by!(name: "teams")
    untracked = create(:department, lastname: "Untracked")
    untracked.group_users.create!(user: jdoe)

    employee.with_connection do |connection|
      expect(connection.replace_attribute("uid=jdoe,ou=employees,dc=example,dc=com", :department,
                                          "Search")).to be(true)
    end

    result = LdapDepartments::SynchronizeUserService.new(jdoe).call
    expect(result).to be_success

    source = LdapDepartments::SynchronizedDepartment.find_by!(source_key: "platform")
    target = LdapDepartments::SynchronizedDepartment.find_by!(source_key: "search")
    assert_completed_move(jdoe, member, team_filter, source, target)
  end

  it "rolls back a scheduled department move when adding the target fails" do
    jdoe = users_with_teams.first
    member = reader_membership(jdoe)
    team_filter = LdapGroups::SynchronizedFilter.find_by!(name: "teams")
    create(:department, lastname: "Untracked").tap { |group| group.group_users.create!(user: jdoe) }

    employee.with_connection do |connection|
      expect(connection.replace_attribute("uid=jdoe,ou=employees,dc=example,dc=com", :department,
                                          "Search")).to be(true)
    end
    before = synchronization_snapshot(jdoe, team_filter, member)
    allow(Rails.logger).to receive(:error).and_call_original
    target = LdapDepartments::SynchronizedDepartment.find_by!(source_key: "search")
    fail_target_addition(target, jdoe)

    2.times do
      expect { described_class.synchronize! }
        .to not_change(LdapDepartments::Membership, :count)
        .and not_change(GroupUser, :count)
      expect(synchronization_snapshot(jdoe, team_filter, member)).to eq(before)
    end
    expect(Rails.logger).to have_received(:error)
      .with(/Failed to synchronize tree 'AD department': ActiveRecord::RecordNotSaved/).twice

    allow(Groups::UpdateService).to receive(:new).and_call_original
    described_class.synchronize!
    source = LdapDepartments::SynchronizedDepartment.find_by!(source_key: "platform")
    target = LdapDepartments::SynchronizedDepartment.find_by!(source_key: "search")
    assert_completed_move(jdoe, member, team_filter, source, target)
  end

  it "revokes a department without changing teams, Reader, or team sync rows" do
    jdoe = users_with_teams.first
    member = reader_membership(jdoe)
    team_sync_ids = LdapGroups::Membership.pluck(:id, :group_id, :user_id).sort

    employee.with_connection do |connection|
      expect(connection.delete_attribute("uid=jdoe,ou=employees,dc=example,dc=com", :department)).to be(true)
    end
    jdoe = login(employee, "jdoe")

    expect(jdoe).to be_active
    expect(jdoe.groups).to all(satisfy { |group| !group.organizational_unit? })
    expect(Group.not_organizational_units.find_by!(lastname: "Shared Team").users).to include(jdoe)
    expect { described_class.synchronize! }
      .to not_change(Group.organizational_units, :count)
      .and not_change(LdapGroups::SynchronizedGroup, :count)
      .and not_change(LdapGroups::SynchronizedFilter, :count)
    expect(LdapGroups::Membership.pluck(:id, :group_id, :user_id).sort).to eq(team_sync_ids)
    expect(member.reload.roles).to contain_exactly(reader)
  end
end
