# frozen_string_literal: true

require_relative "../spec_helper"
require "ladle"

RSpec.describe "LDAP attribute department synchronization", :aggregate_failures, # rubocop:disable RSpec/DescribeClass
               with_ee: %i[ldap_groups] do
  before(:all) do # rubocop:disable RSpec/BeforeAfterAll
    @ldap_server = Ladle::Server.new(
      quiet: true,
      port: ParallelHelper.port_for_ldap.to_s,
      domain: "dc=example,dc=com",
      ldif: Rails.root.join("spec/fixtures/ldap/departments.ldif")
    ).start
  end

  after(:all) do # rubocop:disable RSpec/BeforeAfterAll
    @ldap_server&.stop # rubocop:disable RSpec/InstanceVariable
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

  it "preserves teams and privileges through first login, moves, revocation, and repeated syncs" do # rubocop:disable RSpec/ExampleLength
    employee = ldap_source("employees", "ou=employees,dc=example,dc=com", onthefly_register: true)
    partner = ldap_source("partners", "ou=partners,dc=example,dc=com", onthefly_register: true)
    groups = ldap_source("teams", "dc=example,dc=com", onthefly_register: false)
    department_tree(employee)
    department_tree(partner)

    users = %w[jdoe bsmith hwest kchoi bblank].map { |login| login(employee, login) }
    partner_user = login(partner, "psmith")
    jdoe = users.first

    expect(users + [partner_user]).to all(have_attributes(admin: false))
    expect(Member.where(principal: users + [partner_user])).to be_empty
    expect(Member.where(principal: Group.organizational_units)).to be_empty
    expect(Group.organizational_units.pluck(:lastname)).to contain_exactly(
      "[부서] Platform", "[부서] Search", "[부서] 연구개발"
    )

    platform = Group.organizational_units.find_by!(lastname: "[부서] Platform")
    expect(platform.users).to contain_exactly(jdoe, users.third, partner_user)

    create(:ldap_synchronized_filter,
           name: "teams",
           ldap_auth_source: groups,
           base_dn: "ou=teams,dc=example,dc=com",
           filter_string: "(&(objectClass=groupOfNames)(description=*))",
           group_name_attribute: "description",
           sync_users: false)
    LdapGroups::SynchronizationService.synchronize!

    shared_team = Group.not_organizational_units.find_by!(lastname: "Shared Team")
    other_team = Group.not_organizational_units.find_by!(lastname: "Other Team")
    expect(shared_team.users).to contain_exactly(jdoe, users.second, partner_user)
    expect(other_team.users).to contain_exactly(users.third)
    expect(LdapGroups::Membership.count).to eq(4)

    reader = Role.find_by(name: "Reader") || create(:project_role, name: "Reader", permissions: [:view_project])
    member = create(:member, principal: jdoe, project: create(:project), roles: [reader])
    source_user_id = jdoe.id
    source_group_ids = jdoe.group_ids

    employee.with_connection do |connection|
      expect(connection.replace_attribute("uid=jdoe,ou=employees,dc=example,dc=com", :department,
                                          "연구개발")).to be(true)
    end
    jdoe = login(employee, "jdoe")

    research = Group.organizational_units.find_by!(lastname: "[부서] 연구개발")
    expect(platform.reload.users).not_to include(jdoe)
    expect(research.users).to contain_exactly(users.fourth, jdoe)
    expect(shared_team.reload.users).to include(jdoe)
    expect(jdoe.id).to eq(source_user_id)
    expect(jdoe.group_ids).to match_array(source_group_ids + [research.id] - [platform.id])
    expect(member.reload.roles).to contain_exactly(reader)

    expect { login(employee, "jdoe") }
      .to not_change(Group, :count)
      .and not_change(LdapDepartments::Membership, :count)
      .and not_change(GroupUser, :count)

    employee.with_connection do |connection|
      expect(connection.delete_attribute("uid=jdoe,ou=employees,dc=example,dc=com", :department)).to be(true)
    end
    jdoe = login(employee, "jdoe")
    expect(research.reload.users).not_to include(jdoe)
    expect(shared_team.reload.users).to include(jdoe)
    expect(member.reload.roles).to contain_exactly(reader)
    expect(jdoe).to be_active

    team_sync_ids = LdapGroups::Membership.pluck(:id, :group_id, :user_id).sort
    expect { LdapDepartments::SynchronizationService.synchronize! }
      .to not_change(Group.organizational_units, :count)
      .and not_change(LdapGroups::SynchronizedGroup, :count)
      .and not_change(LdapGroups::SynchronizedFilter, :count)
    expect(LdapGroups::Membership.pluck(:id, :group_id, :user_id).sort).to eq(team_sync_ids)
    expect(member.reload.roles).to contain_exactly(reader)
  end
end
