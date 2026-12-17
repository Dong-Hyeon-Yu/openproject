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
  end
end
