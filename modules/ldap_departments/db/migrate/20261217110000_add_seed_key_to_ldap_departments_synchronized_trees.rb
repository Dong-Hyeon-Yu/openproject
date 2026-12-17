# frozen_string_literal: true

class AddSeedKeyToLdapDepartmentsSynchronizedTrees < ActiveRecord::Migration[8.1]
  def up
    add_column :ldap_departments_synchronized_trees, :seed_key, :string
    add_index :ldap_departments_synchronized_trees,
              %i[ldap_auth_source_id seed_key],
              unique: true,
              name: "index_ldap_department_trees_on_source_and_seed_key"

    execute <<~SQL.squish
      UPDATE ldap_departments_synchronized_trees
      SET seed_key = 'department'
      WHERE source_type = 'user_attribute' AND name = 'department' AND seed_key IS NULL
    SQL
  end

  def down
    remove_index :ldap_departments_synchronized_trees, name: "index_ldap_department_trees_on_source_and_seed_key"
    remove_column :ldap_departments_synchronized_trees, :seed_key
  end
end
