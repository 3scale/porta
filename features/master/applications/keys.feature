@javascript
Feature: Master requires password confirmation to manage a provider's application keys
  In order to prevent a hijacked master session from rotating a provider's credentials
  As master
  I want to be asked for my password again before changing a provider's application keys

  Background:
    Given a provider exists
    And master is the provider
    And master admin is logged in

  @ignore-backend
  Scenario: Regenerate provider key
    Given they are reviewing the provider's application details
    When press "Generate a random user key" within the API Credentials card
    And confirm the dialog
    And fill in "Current password" with "superSecret1234#"
    And press "Confirm Password"
    And should see "You are now in super-user mode! Retry the action, please"
    And press "Generate a random user key" within the API Credentials card
    And confirm the dialog
    Then should see "Generate a random user key" within the API Credentials card

  Scenario: Set a custom app key
    Given they are reviewing the provider's application details
    When follow "Set a custom user key" within the API Credentials card
    And fill in "Current password" with "superSecret1234#"
    And press "Confirm Password"
    And fill in "User key" with "new-valid-key"
    And press "Save"
    Then they should be able to see the key "new-valid-key"

  Scenario: Wrong password does not regenerate the key
    Given they are reviewing the provider's application details
    When press "Generate a random user key" within the API Credentials card
    And confirm the dialog
    And fill in "Current password" with "wrong-password"
    And press "Confirm Password"
    Then should see "wrong password"
