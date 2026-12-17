# frozen_string_literal: true

require "spec_helper"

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
  end
end
