# frozen_string_literal: true

require "rails_helper"

RSpec.describe VolunteerStatus, type: :model do
  it "requires a unique key that is one of the volunteer stages, and a unique name" do
    described_class.create!(key: "inquiry", name: "Inquiry")

    expect(described_class.new(key: "inquiry", name: "New")).not_to be_valid
    expect(described_class.new(key: "applied", name: "Inquiry")).not_to be_valid
    expect(described_class.new(key: "on_hold", name: "On hold")).not_to be_valid
    expect(described_class.new(key: "applied", name: "Applied")).to be_valid
  end

  describe ".names" do
    it "lists every stage's name in order, adding any missing status once" do
      described_class.create!(key: "inquiry", name: "New inquiry")

      expect { described_class.names }.to change(described_class, :count).by(5)
      expect(described_class.names).to eq(
        "inquiry" => "New inquiry",
        "registered_for_info_session" => "Registered for info session",
        "application_eligible" => "Application eligible",
        "application_sent" => "Application sent",
        "applied" => "Applied",
        "deactivated" => "Deactivated"
      )
      expect { described_class.names }.not_to change(described_class, :count)
    end
  end
end
