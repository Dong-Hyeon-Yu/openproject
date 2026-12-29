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

RSpec.describe "Custom design unlocked through configuration",
               :skip_csrf,
               type: :rails_request,
               with_config: { unlocked_features: %w[define_custom_style] } do
  shared_let(:admin) { create(:admin) }

  def page_head
    get home_path
    response.parsed_body.at("head").to_html
  end

  it "does not depend on an Enterprise token" do
    expect(EnterpriseToken).not_to be_active
  end

  it "shows the design page without an upsell banner", :aggregate_failures do
    login_as(admin)

    get custom_style_path(tab: "interface")

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("op-enterprise-banner")
    expect(response.body).to include("OpenProject Navy Blue", "design-color-group-base_colors")
  end

  it "lets an admin switch the color theme" do
    login_as(admin)

    post update_design_themes_path, params: { theme: "OpenProject Navy Blue" }

    expect(CustomStyle.current&.theme).to eq("OpenProject Navy Blue")
  end

  it "applies an interface color to every page", :aggregate_failures do
    login_as(admin)

    post update_design_colors_path, params: { design_colors: [{ "header-bg-color" => "#123456" }] }

    expect(DesignColor.find_by(variable: "header-bg-color")&.hexcode).to eq("#123456")
    expect(page_head).to include("--header-bg-color: #123456")
  end

  it "applies an uploaded logo to every page", :aggregate_failures do
    login_as(admin)
    logo = Rack::Test::UploadedFile.new(Rails.root.join("spec/support/custom_styles/logos/logo_image.png"), "image/png")

    post custom_style_path, params: { custom_style: { logo: } }

    style = CustomStyle.current
    expect(style&.logo).to be_present
    expect(page_head).to include(custom_style_logo_path(digest: style.digest, field: "logo", filename: "logo_image.png"))
  end

  it "applies a saved design to every page", :aggregate_failures do
    create(:custom_style_with_favicon)
    create(:design_color, variable: "header-bg-color", hexcode: "#ABCDEF")
    login_as(admin)

    head = page_head

    expect(head).to include("--header-bg-color: #ABCDEF")
    expect(head).to include(custom_style_favicon_path(digest: CustomStyle.current.digest, filename: "favicon_image.png"))
  end

  it "saves the PDF export cover text color" do
    login_as(admin)

    post update_custom_style_export_cover_text_color_path, params: { export_cover_text_color: "#654321" }

    expect(CustomStyle.current&.export_cover_text_color).to eq("#654321")
  end

  it "shows the design menu entry without an upsell" do
    item = Redmine::MenuManager.items(:admin_menu).find { it.name == :custom_style }

    expect(item.enterprise_feature_missing?).to be(false)
  end

  it "lists the unlock in the frontend configuration" do
    login_as(admin)

    get "/api/v3/configuration"

    expect(response.body).to include_json("define_custom_style".to_json).at_path("availableFeatures")
  end
end
