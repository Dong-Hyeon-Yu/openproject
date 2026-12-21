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

require "spec_helper"
require Rails.root.join("modules/ldap_departments/db/migrate/20261217110000_add_seed_key_to_ldap_departments_synchronized_trees")

RSpec.describe EnvData::LdapSeeder do
  let(:seed_data) { Source::SeedData.new({}) }

  subject(:seeder) { described_class.new(seed_data) }

  context "with department synchronization",
          :settings_reset,
          with_env: {
            OPENPROJECT_SEED_LDAP_FOO_HOST: "localhost",
            OPENPROJECT_SEED_LDAP_FOO_PORT: "389",
            OPENPROJECT_SEED_LDAP_FOO_SECURITY: "plain_ldap",
            OPENPROJECT_SEED_LDAP_FOO_BINDUSER: "uid=admin,ou=system",
            OPENPROJECT_SEED_LDAP_FOO_BINDPASSWORD: "secret",
            OPENPROJECT_SEED_LDAP_FOO_BASEDN: "dc=example,dc=com",
            OPENPROJECT_SEED_LDAP_FOO_FILTER: "(objectClass=user)",
            OPENPROJECT_SEED_LDAP_FOO_SYNC__USERS: "true",
            OPENPROJECT_SEED_LDAP_FOO_LOGIN__MAPPING: "uid",
            OPENPROJECT_SEED_LDAP_FOO_FIRSTNAME__MAPPING: "givenName",
            OPENPROJECT_SEED_LDAP_FOO_LASTNAME__MAPPING: "sn",
            OPENPROJECT_SEED_LDAP_FOO_MAIL__MAPPING: "mail",
            OPENPROJECT_SEED_LDAP_FOO_DEPARTMENT_BASE: "dc=example,dc=com",
            OPENPROJECT_SEED_LDAP_FOO_DEPARTMENT_FILTER: "(objectClass=user)",
            OPENPROJECT_SEED_LDAP_FOO_DEPARTMENT_ATTRIBUTE: "department",
            OPENPROJECT_SEED_LDAP_FOO_DEPARTMENT_NAME__PREFIX: "[부서] ",
            OPENPROJECT_SEED_LDAP_FOO_DEPARTMENT_SYNC__USERS: "false"
          } do
    before do
      reset(:seed_ldap)
      allow(LdapGroups::SynchronizationJob).to receive(:perform_now)
      allow(LdapDepartments::SynchronizationJob).to receive(:perform_now)
    end

    def seed_team_filter
      Setting.seed_ldap["foo"]["groupfilter"] = {
        "teams" => {
          "base" => "ou=teams,dc=example,dc=com",
          "filter" => "(&(objectClass=group)(description=*))",
          "group_attribute" => "description",
          "sync_users" => false
        }
      }
    end

    def remove_department_config
      Setting.seed_ldap["foo"].delete("department")
    end

    def create_team_filter
      seed_team_filter
      seeder.seed!
      LdapGroups::SynchronizedFilter.find_by!(name: "teams")
    end

    it "upserts the native tree and synchronizes it without changing team settings" do
      expect { seeder.seed! }.to change(LdapDepartments::SynchronizedTree, :count).by(1)

      ldap = LdapAuthSource.find_by!(name: "foo")
      tree = ldap.ldap_departments_synchronized_trees.find_by!(name: "department")
      expect(tree).to be_user_attribute
      expect(tree.base_dn).to eq("dc=example,dc=com")
      expect(tree.user_filter_string).to eq("(objectClass=user)")
      expect(tree.department_name_attribute).to eq("department")
      expect(tree.name_prefix).to eq("[부서] ")
      expect(tree.sync_users).to be(false)
      expect(LdapDepartments::SynchronizationJob).to have_received(:perform_now)
      expect(ldap.ldap_groups_synchronized_filters).to be_empty

      expect { seeder.seed! }.not_to change(LdapDepartments::SynchronizedTree, :count)
      expect(tree.reload.name_prefix).to eq("[부서] ")
    end

    it "removes only its former tree when config is deleted" do
      Setting.seed_ldap["foo"]["department"]["base"] = "ou=users,dc=example,dc=com"
      team_filter = create_team_filter
      ldap = LdapAuthSource.find_by!(name: "foo")
      tree = ldap.ldap_departments_synchronized_trees.find_by!(department_name_attribute: "department")
      manual_tree = create(:ldap_synchronized_tree,
                           ldap_auth_source: ldap,
                           base_dn: "ou=manual,dc=example,dc=com")
      user = create(:user)
      reader = Role.find_by(name: "Reader") || create(:project_role, name: "Reader", permissions: [:view_project])
      member = create(:member, principal: user, project: create(:project), roles: [reader])

      remove_department_config
      expect { seeder.seed! }.to change(LdapDepartments::SynchronizedTree, :count).by(-1)

      expect(LdapDepartments::SynchronizedTree.exists?(tree.id)).to be(false)
      expect(manual_tree.reload).to be_present
      expect(team_filter.reload).to be_present
      expect(member.reload.roles).to contain_exactly(reader)
    end

    it "renames one tree without overlap and preserves teams and Reader" do
      team_filter = create_team_filter
      ldap = LdapAuthSource.find_by!(name: "foo")
      tree = ldap.ldap_departments_synchronized_trees.find_by!(name: "department")
      tree_id = tree.id
      user = create(:user)
      reader = Role.find_by(name: "Reader") || create(:project_role, name: "Reader", permissions: [:view_project])
      member = create(:member, principal: user, project: create(:project), roles: [reader])

      Setting.seed_ldap["foo"]["department"]["name"] = "renamed"
      expect { seeder.seed! }.not_to change(LdapDepartments::SynchronizedTree, :count)
      expect(LdapDepartments::SynchronizedTree.find(tree_id).name).to eq("renamed")
      expect { seeder.seed! }.not_to change(LdapDepartments::SynchronizedTree, :count)
      expect(LdapDepartments::SynchronizedTree.find(tree_id).name).to eq("renamed")
      expect(team_filter.reload).to be_present
      expect(member.reload.roles).to contain_exactly(reader)
    end

    context "with a frozen custom-named tree written before seed keys" do
      around do |example|
        migrate_seed_key(:down)
        example.run
      ensure
        migrate_seed_key(:up) unless LdapDepartments::SynchronizedTree.column_names.include?("seed_key")
      end

      it "migrates a fresh database without LDAP seed configuration" do
        allow(Setting).to receive(:seed_ldap).and_return(nil)

        migrate_seed_key(:up)

        expect(LdapDepartments::SynchronizedTree.column_names).to include("seed_key")
      end

      it "adopts only the configured legacy tree and preserves its history on repeated seeds" do
        fixture = create_legacy_department_fixture
        before = department_fixture_state(fixture)
        migrate_seed_key(:up)

        expect { seeder.seed! }.not_to change(LdapDepartments::SynchronizedTree, :count)
        expect(department_fixture_state(fixture)).to eq(before)
        expect(fixture[:tree].reload.seed_key).to eq("department")
        expect(fixture[:unrelated].reload.seed_key).to be_nil

        expect { seeder.seed! }
          .to not_change(LdapDepartments::SynchronizedTree, :count)
          .and not_change(LdapDepartments::Membership, :count)
          .and not_change(GroupUser, :count)
      end

      def migrate_seed_key(direction)
        AddSeedKeyToLdapDepartmentsSynchronizedTrees.migrate(direction)
        LdapDepartments::SynchronizedTree.reset_column_information
      end

      def create_legacy_department_fixture
        Setting.seed_ldap["foo"]["department"]["base"] = "ou=users,dc=example,dc=com"
        Setting.seed_ldap["foo"]["department"]["name"] = "legacy-department"
        seed_team_filter
        ldap = create(:ldap_auth_source, name: "foo", base_dn: "dc=example,dc=com")
        tree = legacy_tree(ldap, base_dn: "ou=users,dc=example,dc=com")
        unrelated = legacy_tree(ldap, base_dn: "ou=manual,dc=example,dc=com")
        user = create(:user)
        sync = create(:ldap_synchronized_department,
                      synchronized_tree: tree,
                      dn: nil,
                      source_key: "platform")
        sync.group.group_users.create!(user:)
        tracking = LdapDepartments::Membership.create!(synchronized_department: sync, user:)
        team_filter = create(:ldap_synchronized_filter,
                             name: "teams",
                             ldap_auth_source: ldap,
                             base_dn: "ou=teams,dc=example,dc=com",
                             filter_string: "(&(objectClass=group)(description=*))",
                             group_name_attribute: "description",
                             sync_users: false)
        reader = Role.find_by(name: "Reader") || create(:project_role, name: "Reader", permissions: [:view_project])
        member = create(:member, principal: user, project: create(:project), roles: [reader])
        { tree:, unrelated:, sync:, tracking:, team_filter:, member: }
      end

      def legacy_tree(ldap_auth_source, base_dn:)
        create(:ldap_synchronized_tree,
               name: "legacy-department",
               ldap_auth_source:,
               base_dn:,
               source_type: :user_attribute,
               user_filter_string: "(objectClass=user)",
               department_name_attribute: "department",
               name_prefix: "[부서] ",
               sync_users: false)
      end

      def department_fixture_state(fixture)
        {
          trees: LdapDepartments::SynchronizedTree.order(:id).pluck(:id, :name, :base_dn),
          departments: LdapDepartments::SynchronizedDepartment.order(:id).pluck(:id, :synchronized_tree_id, :source_key),
          groups: Group.order(:id).pluck(:id, :lastname),
          group_users: GroupUser.order(:id).pluck(:id, :group_id, :user_id),
          tracking: LdapDepartments::Membership.order(:id).pluck(:id, :synchronized_department_id, :user_id),
          team: fixture[:team_filter].reload.attributes.slice("id", "ldap_auth_source_id", "base_dn",
                                                              "filter_string", "group_name_attribute"),
          roles: fixture[:member].reload.member_roles.order(:id).pluck(:id, :role_id)
        }
      end
    end
  end
end
