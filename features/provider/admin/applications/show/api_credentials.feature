@javascript
Feature: Application API credentials

  Background:
    Given a provider
    And a product "My API"
    And the following application plan:
      | Product | Name |
      | My API  | Free |
    And a buyer "Jane"
    And the following application:
      | Buyer | Name   | Product |
      | Jane  | My App | My API  |
    And the provider logs in

  Rule: Backend v1
    Background:
      Given the product uses backend v1
      And the application user key is "key-123"
      And they go to the application's admin page

    Scenario: Set a custom user key
      Given they follow "Set a custom user key" within the API Credentials card
      When the modal is submitted with:
        | User key | my-custom-key |
      Then they should be able to see the key "my-custom-key"

    Scenario: Field "User key" is required
      Given follow "Set a custom user key" within the API Credentials card
      And there is a required field "User key"
      When the modal is submitted with:
        | User key |  |
      Then they should be able to see the key "key-123"

    Scenario: Set an empty custom user key
      Given they follow "Set a custom user key" within the API Credentials card
      When they fill in "User key" with "   "
      And press "Save"
      Then they should be able to see the key "key-123"
      And should see "Key can't be blank"

    Scenario: Set custom user key fails
      Given they follow "Set a custom user key" within the API Credentials card
      When the modal is submitted with:
        | User key | invalid-Ñ$% |
      Then they should be able to see the key "key-123"
      And should see "invalid"

    Scenario: Regenerate the user key
      When they press "Generate a random user key" within the API Credentials card
      And confirm the dialog
      Then should see "Generate a random user key" within the API Credentials card
      And they should not be able to see the key "key-123"

    Scenario: Regenerating the user key fails
      Given the application will return an error when changing its user key
      When they press "Generate a random user key" within the API Credentials card
      And confirm the dialog
      Then they should see a toast alert with text "User key could not be updated"

  Rule: Backend v2
    Background:
      Given the product uses backend v2
      And they go to the application's admin page

    Scenario: Application keys
      Given the application has the following keys:
        | key2345 |
        | key2346 |
      When they go to the application's admin page
      Then they should be able to see the key "key2345"
      And they should be able to see the key "key2346"
      And should see "2 of 5" within the API Credentials card

    Scenario: Adding a custom key
      Given they go to the application's admin page
      And follow "Add custom key" within the API Credentials card
      When the modal is submitted with:
        | Key | new-valid-key |
      Then they should be able to see the key "new-valid-key"

    Scenario: Adding a random key
      Given the application has no keys
      And they go to the application's admin page
      When press "Add random key" within the API Credentials card
      Then there is 1 key within the API Credentials card
      And should see "1 of 5" within the API Credentials card

    Scenario: Adding keys beyond the limit
      Given the application has 5 keys
      When they go to the application's admin page
      Then they should see "5 of 5" within the API Credentials card
      And there should not be a button to "Add random key" within the API Credentials card
      And there should not be a link to "Add custom key" within the API Credentials card

    Scenario: Reaching the limit hides the add actions
      Given the application has 4 keys
      And they go to the application's admin page
      And there should be a button to "Add random key" within the API Credentials card
      When they press "Add random key" within the API Credentials card
      Then they should see "5 of 5" within the API Credentials card
      And there should not be a button to "Add random key" within the API Credentials card

    Scenario: Deleting a key once the limit is reached shows the add actions
      Given the application has the following keys:
        | key-1 |
        | key-2 |
        | key-3 |
        | key-4 |
        | key-5 |
      And they go to the application's admin page
      And there should not be a button to "Add random key" within the API Credentials card
      When they press "Delete" that belongs to application key "key-1"
      And confirm the dialog
      Then they should see "4 of 5" within the API Credentials card
      And there should be a button to "Add random key" within the API Credentials card

    Scenario: Field "Key" is required
      Given the application has 1 key
      And they go to the application's admin page
      When they follow "Add custom key" within the API Credentials card
      And the modal is submitted with:
        | Key |  |
      Then there is a required field "Key"
      And there is 1 key

    Scenario: Adding an invalid custom key
      Given the application has no keys
      And they go to the application's admin page
      And follow "Add custom key" within the API Credentials card
      When the modal is submitted with:
        | Key | k |
      Then they should see "too short"
      And there are 0 keys

    Scenario: Keys are deleteable
      Given the application has the following keys:
        | key-1 |
        | key-2 |
      When they go to the application's admin page
      Then there should be a button to "Delete" that belongs to application key "key-1"
      And there should be a button to "Delete" that belongs to application key "key-2"

    Scenario: Deleting a key
      Given the application has the following keys:
        | key-1 |
        | key-2 |
      And the product has mandatory app key set to "false"
      And they go to the application's admin page
      When they press "Delete" that belongs to application key "key-1"
      And confirm the dialog
      Then there is 1 key
      And they should not be able to see the key "key-1"

    Scenario: Deleting last key when not mandatory
      Given the application has the following key:
        | the-only-key |
      And the product has mandatory app key set to "false"
      And they go to the application's admin page
      When they press "Delete" that belongs to application key "the-only-key"
      And confirm the dialog
      Then there are 0 keys

    Scenario: Trying to delete last key but it's mandatory
      Given the application has the following key:
        | the-only-key |
      And the product has mandatory app key set to "true"
      When they go to the application's admin page
      Then there shouldn't be a button to "Delete" that belongs to application key "the-only-key"

  Rule: OAuth
    Background:
      Given the product uses backend oauth

    Scenario: Client credentials
      Given the application has the following key:
        | secret-123 |
      When they go to the application's admin page
      Then they should see "Client ID" within the API Credentials card
      And they should be able to see the key "secret-123"
      And should see "Redirect URL" within the API Credentials card

    Scenario: Generating a client secret
      Given the application has no keys
      And they go to the application's admin page
      When they press "Generate" within the API Credentials card
      Then should see "Client ID" within the API Credentials card
      And should see "Redirect URL" within the API Credentials card
      And there should be a button to "Regenerate" within the API Credentials card

    Scenario: Regenerating the client secret
      Given the application has the following key:
        | secret-123 |
      And they go to the application's admin page
      When they press "Regenerate" within the API Credentials card
      And confirm the dialog
      Then there should be a button to "Regenerate" within the API Credentials card
      And they should not be able to see the key "secret-123"

    Scenario: Editing the redirect URL
      Given they go to the application's admin page
      And follow "Edit redirect URL" within the API Credentials card
      When the modal is submitted with:
        | Redirect URL | https://example.org/callback |
      Then should see "https://example.org/callback" within the API Credentials card
