-- System categories (owner_id = null) with their field templates.
insert into public.categories (owner_id, key, name, icon, color, sort_order, field_schema) values
(null, 'identity', 'Identity', 'badge', '#534AB7', 10, '[
  {"key":"document_type","label":"Document type","type":"select","options":["National ID card","Passport","Birth certificate","Residence permit","Tax or social security ID","Voter ID","Other"]},
  {"key":"number","label":"Document number","type":"secret"},
  {"key":"issuing_authority","label":"Issuing authority","type":"text"},
  {"key":"place_of_issue","label":"Place of issue","type":"text"}
]'),
(null, 'bank', 'Bank accounts', 'account_balance', '#0F6E56', 15, '[{"key": "bank_name", "label": "Bank", "type": "text"}, {"key": "account_type", "label": "Account type", "type": "select", "options": ["Current / checking", "Savings", "Joint", "Business", "Fixed deposit", "Credit card", "Loan", "Other"]}, {"key": "account_holder", "label": "Account holder", "type": "text"}, {"key": "account_number", "label": "Account number", "type": "secret"}, {"key": "iban", "label": "IBAN", "type": "secret"}, {"key": "swift", "label": "SWIFT / BIC", "type": "text"}, {"key": "routing", "label": "Routing / sort code", "type": "text"}, {"key": "branch", "label": "Branch", "type": "text"}, {"key": "currency", "label": "Currency", "type": "text"}, {"key": "helpline", "label": "Bank helpline", "type": "phone"}]'),
(null, 'phone', 'Phone numbers', 'phone', '#185FA5', 16, '[{"key": "number", "label": "Phone number", "type": "phone"}, {"key": "line_type", "label": "Type", "type": "select", "options": ["Mobile", "Home", "Work", "eSIM", "Emergency", "Other"]}, {"key": "carrier", "label": "Carrier / network", "type": "text"}, {"key": "plan", "label": "Plan", "type": "text"}, {"key": "account_number", "label": "Account / customer number", "type": "secret"}, {"key": "sim_pin", "label": "SIM PIN", "type": "secret"}, {"key": "puk", "label": "PUK code", "type": "secret"}, {"key": "registered_to", "label": "Registered to", "type": "text"}]'),
(null, 'card', 'Bank cards', 'credit_card', '#3C3489', 17, '[{"key": "card_type", "label": "Card type", "type": "select", "options": ["Debit", "Credit", "Prepaid", "Charge", "Business", "Other"]}, {"key": "network", "label": "Network", "type": "select", "options": ["Visa", "Mastercard", "American Express", "UnionPay", "Discover", "JCB", "RuPay", "Other"]}, {"key": "bank_name", "label": "Bank / issuer", "type": "text"}, {"key": "cardholder", "label": "Name on card", "type": "text"}, {"key": "card_number", "label": "Card number", "type": "secret"}, {"key": "last4", "label": "Last 4 digits", "type": "text"}, {"key": "credit_limit", "label": "Credit limit", "type": "number"}, {"key": "statement_day", "label": "Statement day of month", "type": "number"}, {"key": "payment_due_day", "label": "Payment due day of month", "type": "number"}, {"key": "linked_account", "label": "Linked account", "type": "text"}, {"key": "helpline", "label": "Card helpline (lost or stolen)", "type": "phone"}]'),
(null, 'utility', 'Utility bills', 'bolt', '#BA7517', 18, '[{"key": "utility_type", "label": "Utility", "type": "select", "options": ["Electricity", "Gas", "Water", "Internet", "Mobile", "Landline", "TV / streaming", "Waste", "Rent", "Maintenance / HOA", "Other"]}, {"key": "provider", "label": "Provider", "type": "text"}, {"key": "account_number", "label": "Account / customer number", "type": "text"}, {"key": "meter_number", "label": "Meter number", "type": "text"}, {"key": "address", "label": "Service address", "type": "multiline"}, {"key": "billing_cycle", "label": "Billing cycle", "type": "select", "options": ["Monthly", "Every 2 months", "Quarterly", "Yearly"]}, {"key": "usual_amount", "label": "Usual amount", "type": "number"}, {"key": "payment_method", "label": "Paid by", "type": "select", "options": ["Auto-debit", "Card", "Bank transfer", "Cash", "App / wallet", "Other"]}, {"key": "helpline", "label": "Helpline", "type": "phone"}]'),
(null, 'subscription', 'Subscriptions', 'autorenew', '#993556', 19, '[{"key": "service", "label": "Service", "type": "text"}, {"key": "plan", "label": "Plan", "type": "text"}, {"key": "price", "label": "Price", "type": "number"}, {"key": "cycle", "label": "Billing cycle", "type": "select", "options": ["Weekly", "Monthly", "Every 3 months", "Yearly"]}, {"key": "account_email", "label": "Account email", "type": "text"}, {"key": "paid_with", "label": "Paid with", "type": "text"}]'),
(null, 'membership', 'Memberships and loyalty', 'loyalty', '#D85A30', 125, '[{"key": "organization", "label": "Club / programme", "type": "text"}, {"key": "member_number", "label": "Member number", "type": "text"}, {"key": "tier", "label": "Tier / level", "type": "text"}, {"key": "points", "label": "Points / balance", "type": "number"}]'),
(null, 'tax', 'Tax', 'account_balance_wallet', '#5F5E5A', 126, '[{"key": "record_type", "label": "Record type", "type": "select", "options": ["Tax return", "Assessment", "Payment receipt", "Tax certificate", "Wealth / asset statement", "Other"]}, {"key": "tax_year", "label": "Tax year", "type": "text"}, {"key": "tax_id", "label": "Tax ID", "type": "secret"}, {"key": "authority", "label": "Tax office / authority", "type": "text"}, {"key": "amount", "label": "Amount", "type": "number"}]'),
(null, 'pet', 'Pets', 'pets', '#639922', 127, '[{"key": "pet_name", "label": "Pet's name", "type": "text"}, {"key": "species", "label": "Species / breed", "type": "text"}, {"key": "record_type", "label": "Record type", "type": "select", "options": ["Vaccination", "Vet visit", "Microchip", "Registration / licence", "Insurance", "Other"]}, {"key": "microchip", "label": "Microchip number", "type": "text"}, {"key": "vet", "label": "Vet / clinic", "type": "text"}]'),
(null, 'email', 'Email accounts', 'alternate_email', '#185FA5', 20, '[{"key": "email", "label": "Email address", "type": "text"}, {"key": "provider", "label": "Provider", "type": "select", "options": ["Gmail", "Outlook / Microsoft", "iCloud", "Yahoo", "Proton", "Work / company", "Other"]}, {"key": "password", "label": "Password", "type": "secret"}, {"key": "recovery_email", "label": "Recovery email", "type": "text"}, {"key": "recovery_phone", "label": "Recovery phone", "type": "phone"}, {"key": "two_factor", "label": "Two-step verification", "type": "select", "options": ["Authenticator app", "SMS", "Security key", "Email", "Off"]}, {"key": "backup_codes", "label": "Backup codes", "type": "secret"}]'),
(null, 'login', 'Logins and passwords', 'key', '#534AB7', 21, '[{"key": "website", "label": "Website or app", "type": "text"}, {"key": "username", "label": "Username or email", "type": "text"}, {"key": "password", "label": "Password", "type": "secret"}, {"key": "pin", "label": "PIN", "type": "secret"}, {"key": "security_qa", "label": "Security questions and answers", "type": "secret"}, {"key": "two_factor", "label": "Two-step verification", "type": "select", "options": ["Authenticator app", "SMS", "Security key", "Email", "Off"]}]'),
(null, 'wifi', 'Wi-Fi networks', 'wifi', '#0F6E56', 22, '[{"key": "network", "label": "Network name (SSID)", "type": "text"}, {"key": "password", "label": "Password", "type": "secret"}, {"key": "security", "label": "Security", "type": "select", "options": ["WPA2", "WPA3", "WPA/WPA2", "WEP", "Open"]}, {"key": "router", "label": "Router admin address", "type": "text"}, {"key": "router_password", "label": "Router admin password", "type": "secret"}]'),
(null, 'medical', 'Medical', 'medical_services', '#D85A30', 20, '[
  {"key":"record_type","label":"Record type","type":"select","options":["Doctor visit","Prescription","Lab report","Vaccination","Allergy","Surgery","Scan / X-ray","Other"]},
  {"key":"doctor","label":"Doctor","type":"text"},
  {"key":"hospital","label":"Hospital / clinic","type":"text"},
  {"key":"diagnosis","label":"Diagnosis / summary","type":"multiline"},
  {"key":"medications","label":"Medications","type":"multiline"}
]'),
(null, 'driving', 'Driving', 'drive_eta', '#185FA5', 30, '[
  {"key":"licence_number","label":"Licence number","type":"secret"},
  {"key":"licence_class","label":"Licence class","type":"text"},
  {"key":"issuing_authority","label":"Issuing authority","type":"text"},
  {"key":"international","label":"International licence","type":"select","options":["No","Yes"]}
]'),
(null, 'vehicle', 'Vehicle', 'directions_car', '#0F6E56', 40, '[
  {"key":"record_type","label":"Record type","type":"select","options":["Registration","Road tax","Insurance","Service","Inspection","Purchase","Other"]},
  {"key":"make_model","label":"Make and model","type":"text"},
  {"key":"year","label":"Model year","type":"number"},
  {"key":"registration_number","label":"Registration number","type":"text"},
  {"key":"chassis_number","label":"Chassis number","type":"secret"},
  {"key":"engine_number","label":"Engine number","type":"secret"},
  {"key":"odometer","label":"Odometer (km)","type":"number"}
]'),
(null, 'family', 'Family', 'family_restroom', '#993556', 50, '[
  {"key":"record_type","label":"Record type","type":"select","options":["Marriage certificate","Family registration","Divorce papers","Adoption papers","Guardianship","Other"]},
  {"key":"reference_number","label":"Reference number","type":"text"},
  {"key":"authority","label":"Issuing authority","type":"text"}
]'),
(null, 'insurance', 'Insurance', 'shield', '#3B6D11', 60, '[
  {"key":"insurance_type","label":"Type","type":"select","options":["Health","Life","Vehicle","Home","Travel","Other"]},
  {"key":"provider","label":"Provider","type":"text"},
  {"key":"policy_number","label":"Policy number","type":"secret"},
  {"key":"coverage","label":"Coverage","type":"text"},
  {"key":"premium","label":"Premium","type":"number"},
  {"key":"helpline","label":"Helpline","type":"phone"}
]'),
(null, 'travel', 'Travel', 'flight', '#378ADD', 70, '[
  {"key":"record_type","label":"Record type","type":"select","options":["Visa","Residence permit","Ticket","Travel vaccination","Other"]},
  {"key":"country","label":"Country","type":"text"},
  {"key":"reference_number","label":"Reference number","type":"secret"},
  {"key":"entries","label":"Entries","type":"select","options":["Single","Multiple"]}
]'),
(null, 'education', 'Education', 'school', '#7F77DD', 80, '[
  {"key":"qualification","label":"Qualification","type":"text"},
  {"key":"institution","label":"Institution","type":"text"},
  {"key":"year","label":"Year","type":"number"},
  {"key":"grade","label":"Grade / CGPA","type":"text"},
  {"key":"credential_id","label":"Credential ID","type":"text"}
]'),
(null, 'employment', 'Employment', 'work', '#5F5E5A', 90, '[
  {"key":"employer","label":"Employer","type":"text"},
  {"key":"designation","label":"Designation","type":"text"},
  {"key":"record_type","label":"Record type","type":"select","options":["Contract","Offer letter","Experience letter","Payslip","Tax certificate","Other"]},
  {"key":"employee_id","label":"Employee ID","type":"text"}
]'),
(null, 'property', 'Property', 'home', '#854F0B', 100, '[
  {"key":"record_type","label":"Record type","type":"select","options":["Registry / title deed","Rent agreement","Utility bill","Property tax","Map approval","Other"]},
  {"key":"address","label":"Address","type":"multiline"},
  {"key":"reference_number","label":"Reference number","type":"text"}
]'),
(null, 'warranty', 'Warranties and receipts', 'receipt_long', '#BA7517', 110, '[
  {"key":"product","label":"Product","type":"text"},
  {"key":"store","label":"Store","type":"text"},
  {"key":"price","label":"Price","type":"number"},
  {"key":"serial_number","label":"Serial number","type":"text"}
]'),
(null, 'legal', 'Legal', 'gavel', '#444441', 120, '[
  {"key":"record_type","label":"Record type","type":"select","options":["Will","Power of attorney","Affidavit","Court document","Agreement","Other"]},
  {"key":"lawyer","label":"Lawyer","type":"text"},
  {"key":"reference_number","label":"Reference number","type":"text"}
]'),
(null, 'other', 'Other', 'folder', '#888780', 999, '[]')
on conflict do nothing;

-- Daily reminder generation (enable the pg_cron extension in the dashboard first).
-- select cron.schedule('reckip-reminders', '0 3 * * *', $$ select public.generate_due_reminders(); $$);
