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

module LdapDepartments
  # Entry point for the department synchronization. For every configured tree it first mirrors the
  # organizational unit structure into departments and then assigns the users found below the base.
  class SynchronizationService
    ATTRIBUTE_LOCK_NAME = "LdapDepartments::AttributeSynchronization"

    SERVICES = {
      "organizational_unit" => [SynchronizeTreeService, SynchronizeMembersService],
      "user_attribute" => [SynchronizeAttributeTreeService, SynchronizeAttributeMembersService]
    }.freeze

    def self.synchronize!
      User.system.run_given do
        new.call
      end
    end

    # Synchronize a single tree (used by the per-tree background job).
    def self.synchronize_tree!(tree)
      User.system.run_given do
        new.synchronize_tree(tree)
      end
    end

    def call
      SynchronizedTree.includes(:ldap_auth_source).find_each do |tree|
        synchronize_tree(tree)
      end
    end

    def synchronize_tree(tree)
      tree_service, members_service = SERVICES.fetch(tree.source_type)
      if tree.user_attribute?
        synchronize_attribute_tree(tree, tree_service, members_service)
      else
        synchronize_structure(tree, tree_service)
        synchronize_members(tree, members_service)
      end
    rescue StandardError => e
      Rails.logger.error "[LDAP departments] Failed to synchronize tree '#{tree.name}': #{e.class}: #{e.message}"
    end

    private

    def synchronize_attribute_tree(tree, tree_service, members_service)
      OpenProject::Mutex.with_advisory_lock_transaction(tree.ldap_auth_source, ATTRIBUTE_LOCK_NAME) do
        ensure_success!(synchronize_structure(tree, tree_service))
        ensure_success!(synchronize_members(tree, members_service))
      end
    end

    def ensure_success!(result)
      raise ActiveRecord::RecordNotSaved, result.message unless result.success?
    end

    def synchronize_structure(tree, service)
      Rails.logger.info { "[LDAP departments] Synchronizing structure for tree '#{tree.name}'" }
      service.new(tree).call
    end

    def synchronize_members(tree, service)
      Rails.logger.info { "[LDAP departments] Synchronizing members for tree '#{tree.name}'" }
      service.new(tree).call
    end
  end
end
