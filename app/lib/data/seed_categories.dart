// Built-in record categories and their field templates.
// (Same list as supabase/migrations/20261124000002_seed_categories.sql.)
const List<Map<String, dynamic>> seedCategories = [
  {
    "id": "email",
    "key": "email",
    "name": "Email accounts",
    "icon": "alternate_email",
    "color": "#185FA5",
    "sort_order": 20,
    "field_schema": [
      {
        "key": "email",
        "label": "Email address",
        "type": "text"
      },
      {
        "key": "provider",
        "label": "Provider",
        "type": "select",
        "options": [
          "Gmail",
          "Outlook / Microsoft",
          "iCloud",
          "Yahoo",
          "Proton",
          "Work / company",
          "Other"
        ]
      },
      {
        "key": "password",
        "label": "Password",
        "type": "secret"
      },
      {
        "key": "recovery_email",
        "label": "Recovery email",
        "type": "text"
      },
      {
        "key": "recovery_phone",
        "label": "Recovery phone",
        "type": "phone"
      },
      {
        "key": "two_factor",
        "label": "Two-step verification",
        "type": "select",
        "options": [
          "Authenticator app",
          "SMS",
          "Security key",
          "Email",
          "Off"
        ]
      },
      {
        "key": "backup_codes",
        "label": "Backup codes",
        "type": "secret"
      }
    ]
  },
  {
    "id": "login",
    "key": "login",
    "name": "Logins and passwords",
    "icon": "key",
    "color": "#534AB7",
    "sort_order": 21,
    "field_schema": [
      {
        "key": "website",
        "label": "Website or app",
        "type": "text"
      },
      {
        "key": "username",
        "label": "Username or email",
        "type": "text"
      },
      {
        "key": "password",
        "label": "Password",
        "type": "secret"
      },
      {
        "key": "pin",
        "label": "PIN",
        "type": "secret"
      },
      {
        "key": "security_qa",
        "label": "Security questions and answers",
        "type": "secret"
      },
      {
        "key": "two_factor",
        "label": "Two-step verification",
        "type": "select",
        "options": [
          "Authenticator app",
          "SMS",
          "Security key",
          "Email",
          "Off"
        ]
      }
    ]
  },
  {
    "id": "wifi",
    "key": "wifi",
    "name": "Wi-Fi networks",
    "icon": "wifi",
    "color": "#0F6E56",
    "sort_order": 22,
    "field_schema": [
      {
        "key": "network",
        "label": "Network name (SSID)",
        "type": "text"
      },
      {
        "key": "password",
        "label": "Password",
        "type": "secret"
      },
      {
        "key": "security",
        "label": "Security",
        "type": "select",
        "options": [
          "WPA2",
          "WPA3",
          "WPA/WPA2",
          "WEP",
          "Open"
        ]
      },
      {
        "key": "router",
        "label": "Router admin address",
        "type": "text"
      },
      {
        "key": "router_username",
        "label": "Router admin username",
        "type": "text"
      },
      {
        "key": "router_password",
        "label": "Router admin password",
        "type": "secret"
      }
    ]
  },
  {
    "id": "card",
    "key": "card",
    "name": "Bank cards",
    "icon": "credit_card",
    "color": "#3C3489",
    "sort_order": 17,
    "expiry_label": "Card expiry",
    "field_schema": [
      {
        "key": "card_type",
        "label": "Card type",
        "type": "select",
        "options": [
          "Debit",
          "Credit",
          "Prepaid",
          "Charge",
          "Business",
          "Other"
        ]
      },
      {
        "key": "network",
        "label": "Network",
        "type": "select",
        "options": [
          "Visa",
          "Mastercard",
          "American Express",
          "UnionPay",
          "Discover",
          "JCB",
          "RuPay",
          "Other"
        ]
      },
      {
        "key": "bank_name",
        "label": "Bank / issuer",
        "type": "text"
      },
      {
        "key": "cardholder",
        "label": "Name on card",
        "type": "text"
      },
      {
        "key": "card_number",
        "label": "Card number",
        "type": "secret"
      },
      {
        "key": "last4",
        "label": "Last 4 digits",
        "type": "text"
      },
      {
        "key": "credit_limit",
        "label": "Credit limit",
        "type": "number"
      },
      {
        "key": "statement_day",
        "label": "Statement day of month",
        "type": "number"
      },
      {
        "key": "payment_due_day",
        "label": "Payment due day of month",
        "type": "number"
      },
      {
        "key": "linked_account",
        "label": "Linked account",
        "type": "text"
      },
      {
        "key": "helpline",
        "label": "Card helpline (lost or stolen)",
        "type": "phone"
      }
    ]
  },
  {
    "id": "utility",
    "key": "utility",
    "name": "Utility bills",
    "icon": "bolt",
    "color": "#BA7517",
    "sort_order": 18,
    "expiry_label": "Next due date",
    "field_schema": [
      {
        "key": "utility_type",
        "label": "Utility",
        "type": "select",
        "options": [
          "Electricity",
          "Gas",
          "Water",
          "Internet",
          "Mobile",
          "Landline",
          "TV / streaming",
          "Waste",
          "Rent",
          "Maintenance / HOA",
          "Other"
        ]
      },
      {
        "key": "provider",
        "label": "Provider",
        "type": "text"
      },
      {
        "key": "account_number",
        "label": "Account / customer number",
        "type": "text"
      },
      {
        "key": "meter_number",
        "label": "Meter number",
        "type": "text"
      },
      {
        "key": "address",
        "label": "Service address",
        "type": "multiline"
      },
      {
        "key": "billing_cycle",
        "label": "Billing cycle",
        "type": "select",
        "options": [
          "Monthly",
          "Every 2 months",
          "Quarterly",
          "Yearly"
        ]
      },
      {
        "key": "usual_amount",
        "label": "Usual amount",
        "type": "number"
      },
      {
        "key": "payment_method",
        "label": "Paid by",
        "type": "select",
        "options": [
          "Auto-debit",
          "Card",
          "Bank transfer",
          "Cash",
          "App / wallet",
          "Other"
        ]
      },
      {
        "key": "helpline",
        "label": "Helpline",
        "type": "phone"
      }
    ]
  },
  {
    "id": "subscription",
    "key": "subscription",
    "name": "Subscriptions",
    "icon": "autorenew",
    "color": "#993556",
    "sort_order": 19,
    "expiry_label": "Next renewal",
    "field_schema": [
      {
        "key": "service",
        "label": "Service",
        "type": "text"
      },
      {
        "key": "plan",
        "label": "Plan",
        "type": "text"
      },
      {
        "key": "price",
        "label": "Price",
        "type": "number"
      },
      {
        "key": "cycle",
        "label": "Billing cycle",
        "type": "select",
        "options": [
          "Weekly",
          "Monthly",
          "Every 3 months",
          "Yearly"
        ]
      },
      {
        "key": "account_email",
        "label": "Account email",
        "type": "text"
      },
      {
        "key": "paid_with",
        "label": "Paid with",
        "type": "text"
      }
    ]
  },
  {
    "id": "membership",
    "key": "membership",
    "name": "Memberships and loyalty",
    "icon": "loyalty",
    "color": "#D85A30",
    "sort_order": 125,
    "expiry_label": "Valid until",
    "field_schema": [
      {
        "key": "organization",
        "label": "Club / programme",
        "type": "text"
      },
      {
        "key": "member_number",
        "label": "Member number",
        "type": "text"
      },
      {
        "key": "tier",
        "label": "Tier / level",
        "type": "text"
      },
      {
        "key": "points",
        "label": "Points / balance",
        "type": "number"
      }
    ]
  },
  {
    "id": "tax",
    "key": "tax",
    "name": "Tax",
    "icon": "account_balance_wallet",
    "color": "#5F5E5A",
    "sort_order": 126,
    "expiry_label": "Filing deadline",
    "field_schema": [
      {
        "key": "record_type",
        "label": "Record type",
        "type": "select",
        "options": [
          "Tax return",
          "Assessment",
          "Payment receipt",
          "Tax certificate",
          "Wealth / asset statement",
          "Other"
        ]
      },
      {
        "key": "tax_year",
        "label": "Tax year",
        "type": "text"
      },
      {
        "key": "tax_id",
        "label": "Tax ID",
        "type": "secret"
      },
      {
        "key": "authority",
        "label": "Tax office / authority",
        "type": "text"
      },
      {
        "key": "amount",
        "label": "Amount",
        "type": "number"
      }
    ]
  },
  {
    "id": "pet",
    "key": "pet",
    "name": "Pets",
    "icon": "pets",
    "color": "#639922",
    "sort_order": 127,
    "expiry_label": "Next vaccination due",
    "field_schema": [
      {
        "key": "pet_name",
        "label": "Pet's name",
        "type": "text"
      },
      {
        "key": "species",
        "label": "Species / breed",
        "type": "text"
      },
      {
        "key": "record_type",
        "label": "Record type",
        "type": "select",
        "options": [
          "Vaccination",
          "Vet visit",
          "Microchip",
          "Registration / licence",
          "Insurance",
          "Other"
        ]
      },
      {
        "key": "microchip",
        "label": "Microchip number",
        "type": "text"
      },
      {
        "key": "vet",
        "label": "Vet / clinic",
        "type": "text"
      }
    ]
  },
  {
    "id": "bank",
    "key": "bank",
    "name": "Bank accounts",
    "icon": "account_balance",
    "color": "#0F6E56",
    "sort_order": 15,
    "field_schema": [
      {
        "key": "bank_name",
        "label": "Bank",
        "type": "text"
      },
      {
        "key": "account_type",
        "label": "Account type",
        "type": "select",
        "options": [
          "Current / checking",
          "Savings",
          "Joint",
          "Business",
          "Fixed deposit",
          "Credit card",
          "Loan",
          "Other"
        ]
      },
      {
        "key": "account_holder",
        "label": "Account holder",
        "type": "text"
      },
      {
        "key": "account_number",
        "label": "Account number",
        "type": "secret"
      },
      {
        "key": "iban",
        "label": "IBAN",
        "type": "secret"
      },
      {
        "key": "swift",
        "label": "SWIFT / BIC",
        "type": "text"
      },
      {
        "key": "routing",
        "label": "Routing / sort code",
        "type": "text"
      },
      {
        "key": "branch",
        "label": "Branch",
        "type": "text"
      },
      {
        "key": "currency",
        "label": "Currency",
        "type": "text"
      },
      {
        "key": "helpline",
        "label": "Bank helpline",
        "type": "phone"
      }
    ]
  },
  {
    "id": "phone",
    "key": "phone",
    "name": "Phone numbers",
    "icon": "phone",
    "color": "#185FA5",
    "sort_order": 16,
    "field_schema": [
      {
        "key": "number",
        "label": "Phone number",
        "type": "phone"
      },
      {
        "key": "line_type",
        "label": "Type",
        "type": "select",
        "options": [
          "Mobile",
          "Home",
          "Work",
          "eSIM",
          "Emergency",
          "Other"
        ]
      },
      {
        "key": "carrier",
        "label": "Carrier / network",
        "type": "text"
      },
      {
        "key": "plan",
        "label": "Plan",
        "type": "text"
      },
      {
        "key": "account_number",
        "label": "Account / customer number",
        "type": "secret"
      },
      {
        "key": "sim_pin",
        "label": "SIM PIN",
        "type": "secret"
      },
      {
        "key": "puk",
        "label": "PUK code",
        "type": "secret"
      },
      {
        "key": "registered_to",
        "label": "Registered to",
        "type": "text"
      }
    ]
  },
  {
    "id": "identity",
    "key": "identity",
    "name": "Identity",
    "icon": "badge",
    "color": "#534AB7",
    "sort_order": 10,
    "field_schema": [
      {
        "key": "document_type",
        "label": "Document type",
        "type": "select",
        "options": [
          "National ID card",
          "Passport",
          "Birth certificate",
          "Residence permit",
          "Tax or social security ID",
          "Voter ID",
          "Other"
        ]
      },
      {
        "key": "number",
        "label": "Document number",
        "type": "secret"
      },
      {
        "key": "issuing_authority",
        "label": "Issuing authority",
        "type": "text"
      },
      {
        "key": "place_of_issue",
        "label": "Place of issue",
        "type": "text"
      }
    ]
  },
  {
    "id": "medical",
    "key": "medical",
    "name": "Medical",
    "icon": "medical_services",
    "color": "#D85A30",
    "sort_order": 20,
    "field_schema": [
      {
        "key": "record_date",
        "label": "Date",
        "type": "date"
      },
      {
        "key": "record_type",
        "label": "Record type",
        "type": "select",
        "options": [
          "Doctor visit",
          "Prescription",
          "Lab report",
          "Vaccination",
          "Allergy",
          "Surgery",
          "Scan / X-ray",
          "Other"
        ]
      },
      {
        "key": "doctor",
        "label": "Doctor",
        "type": "text"
      },
      {
        "key": "hospital",
        "label": "Hospital / clinic",
        "type": "text"
      },
      {
        "key": "diagnosis",
        "label": "Diagnosis / summary",
        "type": "multiline"
      },
      {
        "key": "medications",
        "label": "Medications",
        "type": "multiline"
      }
    ]
  },
  {
    "id": "driving",
    "key": "driving",
    "name": "Driving",
    "icon": "drive_eta",
    "color": "#185FA5",
    "sort_order": 30,
    "field_schema": [
      {
        "key": "licence_number",
        "label": "Licence number",
        "type": "secret"
      },
      {
        "key": "licence_class",
        "label": "Licence class",
        "type": "text"
      },
      {
        "key": "issuing_authority",
        "label": "Issuing authority",
        "type": "text"
      },
      {
        "key": "international",
        "label": "International licence",
        "type": "select",
        "options": [
          "No",
          "Yes"
        ]
      }
    ]
  },
  {
    "id": "vehicle",
    "expiry_label": "Expiry / due date",
    "key": "vehicle",
    "name": "Vehicle",
    "icon": "directions_car",
    "color": "#0F6E56",
    "sort_order": 40,
    "field_schema": [
      {
        "key": "record_type",
        "label": "Record type",
        "type": "select",
        "options": [
          "Registration",
          "Road tax",
          "Insurance",
          "Service",
          "Inspection",
          "Purchase",
          "Other"
        ]
      },
      {
        "key": "make_model",
        "label": "Make and model",
        "type": "text"
      },
      {
        "key": "year",
        "label": "Model year",
        "type": "number"
      },
      {
        "key": "registration_number",
        "label": "Registration number",
        "type": "text"
      },
      {
        "key": "chassis_number",
        "label": "Chassis number",
        "type": "secret"
      },
      {
        "key": "engine_number",
        "label": "Engine number",
        "type": "secret"
      },
      {
        "key": "odometer",
        "label": "Odometer (km)",
        "type": "number"
      }
    ]
  },
  {
    "id": "family",
    "key": "family",
    "name": "Family",
    "icon": "family_restroom",
    "color": "#993556",
    "sort_order": 50,
    "field_schema": [
      {
        "key": "record_type",
        "label": "Record type",
        "type": "select",
        "options": [
          "Marriage certificate",
          "Family registration",
          "Divorce papers",
          "Adoption papers",
          "Guardianship",
          "Other"
        ]
      },
      {
        "key": "reference_number",
        "label": "Reference number",
        "type": "text"
      },
      {
        "key": "authority",
        "label": "Issuing authority",
        "type": "text"
      }
    ]
  },
  {
    "id": "insurance",
    "expiry_label": "Renewal date",
    "key": "insurance",
    "name": "Insurance",
    "icon": "shield",
    "color": "#3B6D11",
    "sort_order": 60,
    "field_schema": [
      {
        "key": "insurance_type",
        "label": "Type",
        "type": "select",
        "options": [
          "Health",
          "Life",
          "Vehicle",
          "Home",
          "Travel",
          "Other"
        ]
      },
      {
        "key": "provider",
        "label": "Provider",
        "type": "text"
      },
      {
        "key": "policy_number",
        "label": "Policy number",
        "type": "secret"
      },
      {
        "key": "coverage",
        "label": "Coverage",
        "type": "text"
      },
      {
        "key": "premium",
        "label": "Premium",
        "type": "number"
      },
      {
        "key": "helpline",
        "label": "Helpline",
        "type": "phone"
      }
    ]
  },
  {
    "id": "travel",
    "key": "travel",
    "name": "Travel",
    "icon": "flight",
    "color": "#378ADD",
    "sort_order": 70,
    "field_schema": [
      {
        "key": "record_type",
        "label": "Record type",
        "type": "select",
        "options": [
          "Visa",
          "Residence permit",
          "Ticket",
          "Travel vaccination",
          "Other"
        ]
      },
      {
        "key": "country",
        "label": "Country",
        "type": "text"
      },
      {
        "key": "reference_number",
        "label": "Reference number",
        "type": "secret"
      },
      {
        "key": "entries",
        "label": "Entries",
        "type": "select",
        "options": [
          "Single",
          "Multiple"
        ]
      }
    ]
  },
  {
    "id": "education",
    "key": "education",
    "name": "Education",
    "icon": "school",
    "color": "#7F77DD",
    "sort_order": 80,
    "field_schema": [
      {
        "key": "qualification",
        "label": "Qualification",
        "type": "text"
      },
      {
        "key": "institution",
        "label": "Institution",
        "type": "text"
      },
      {
        "key": "year",
        "label": "Year",
        "type": "number"
      },
      {
        "key": "grade",
        "label": "Grade / CGPA",
        "type": "text"
      },
      {
        "key": "credential_id",
        "label": "Credential ID",
        "type": "text"
      }
    ]
  },
  {
    "id": "employment",
    "key": "employment",
    "name": "Employment",
    "icon": "work",
    "color": "#5F5E5A",
    "sort_order": 90,
    "field_schema": [
      {
        "key": "employer",
        "label": "Employer",
        "type": "text"
      },
      {
        "key": "designation",
        "label": "Designation",
        "type": "text"
      },
      {
        "key": "record_type",
        "label": "Record type",
        "type": "select",
        "options": [
          "Contract",
          "Offer letter",
          "Experience letter",
          "Payslip",
          "Tax certificate",
          "Other"
        ]
      },
      {
        "key": "employee_id",
        "label": "Employee ID",
        "type": "text"
      }
    ]
  },
  {
    "id": "property",
    "key": "property",
    "name": "Property",
    "icon": "home",
    "color": "#854F0B",
    "sort_order": 100,
    "field_schema": [
      {
        "key": "record_type",
        "label": "Record type",
        "type": "select",
        "options": [
          "Registry / title deed",
          "Rent agreement",
          "Utility bill",
          "Property tax",
          "Map approval",
          "Other"
        ]
      },
      {
        "key": "address",
        "label": "Address",
        "type": "multiline"
      },
      {
        "key": "reference_number",
        "label": "Reference number",
        "type": "text"
      }
    ]
  },
  {
    "id": "warranty",
    "key": "warranty",
    "name": "Warranties and receipts",
    "icon": "receipt_long",
    "color": "#BA7517",
    "sort_order": 110,
    "field_schema": [
      {
        "key": "product",
        "label": "Product",
        "type": "text"
      },
      {
        "key": "store",
        "label": "Store",
        "type": "text"
      },
      {
        "key": "price",
        "label": "Price",
        "type": "number"
      },
      {
        "key": "serial_number",
        "label": "Serial number",
        "type": "text"
      }
    ]
  },
  {
    "id": "legal",
    "key": "legal",
    "name": "Legal",
    "icon": "gavel",
    "color": "#444441",
    "sort_order": 120,
    "field_schema": [
      {
        "key": "record_type",
        "label": "Record type",
        "type": "select",
        "options": [
          "Will",
          "Power of attorney",
          "Affidavit",
          "Court document",
          "Agreement",
          "Other"
        ]
      },
      {
        "key": "lawyer",
        "label": "Lawyer",
        "type": "text"
      },
      {
        "key": "reference_number",
        "label": "Reference number",
        "type": "text"
      }
    ]
  },
  {
    "id": "other",
    "key": "other",
    "name": "Other",
    "icon": "folder",
    "color": "#888780",
    "sort_order": 999,
    "field_schema": []
  }
];
