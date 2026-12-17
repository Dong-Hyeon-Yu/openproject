# frozen_string_literal: true

class AddSeedKeyToLdapDepartmentsSynchronizedTrees < ActiveRecord::Migration[8.1]
  def up
    add_column :ldap_departments_synchronized_trees, :seed_key, :string
    add_index :ldap_departments_synchronized_trees,
              %i[ldap_auth_source_id seed_key],
              unique: true,
              name: "index_ldap_department_trees_on_source_and_seed_key"

    Setting.seed_ldap.to_h.each do |source_name, options|
      backfill_seed_key(source_name, options["department"])
    end
  end

  def down
    remove_index :ldap_departments_synchronized_trees, name: "index_ldap_department_trees_on_source_and_seed_key"
    remove_column :ldap_departments_synchronized_trees, :seed_key
  end

  private

  def backfill_seed_key(source_name, options)
    return if options.blank?

    LdapAuthSource.where(name: source_name).find_each do |ldap|
      legacy_department_trees(ldap, options).update_all(seed_key: "department")
    end
  end

  def legacy_department_trees(ldap, options)
    LdapDepartments::SynchronizedTree.where(
      ldap_auth_source: ldap,
      source_type: :user_attribute,
      name: options.fetch("name", "department"),
      base_dn: options["base"].presence || ldap.base_dn,
      user_filter_string: options["filter"].presence,
      department_name_attribute: options["attribute"],
      name_prefix: options["name_prefix"],
      sync_users: ActiveRecord::Type::Boolean.new.deserialize(options.fetch("sync_users", false)),
      seed_key: nil
    )
  end
end
