
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../widgets/custom_bottom_nav_bar.dart';

class ContactUsScreen extends StatefulWidget {
  const ContactUsScreen({super.key});

  @override
  State<ContactUsScreen> createState() => _ContactUsScreenState();
}

class _ContactUsScreenState extends State<ContactUsScreen> {
  final _formKey = GlobalKey<FormState>();

  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _unitOrAccountController = TextEditingController();
  final TextEditingController _subjectController = TextEditingController();
  final TextEditingController _messageController = TextEditingController();

  String _selectedCategory = 'General Inquiry';
  String? _copiedKey;
  bool _isSubmitting = false;
  int? _expandedFaq = 0; // First FAQ expanded by default matching JSX

  final List<String> _categories = [
    'General Inquiry',
    'Billing & Payment',
    'Gas Meter Discrepancy',
    'Disconnection / Move-Out',
    'New Connection / Renewal',
    'Urgent / Safety Concern',
  ];

  final List<Map<String, String>> _faqs = [
    {
      'q': 'How can I pay my LPG monthly gas bill?',
      'a':
          'You can securely pay your bill online via the \'Pending Payment\' section in your customer portal using Credit/Debit card. Instant payment receipts and updated account statements are generated immediately.',
    },
    {
      'q': 'What should I do immediately if I smell gas or suspect a leak?',
      'a':
          '1. Turn off your emergency gas isolation valve immediately. 2. Extinguish all open flames and do NOT operate any electrical switches. 3. Open doors and windows for ventilation. 4. Evacuate the premises and call UAE Civil Defense at 997 or contact our support team.',
    },
    {
      'q': 'How is my monthly gas consumption calculated?',
      'a':
          'Our smart meter telemetry reads your gas consumption in cubic meters (m³). The bill calculates units consumed based on the approved regulatory tariff and applicable maintenance fees.',
    },
    {
      'q': 'How can I request a final settlement or service disconnection?',
      'a':
          'Submit an email inquiry through the above contact form by selecting the \'Disconnection / Move-Out\' category, or directly contact the administrator at support.lpg@freesia.ae or call 8008324847 with your apartment number, meter details, and move-out date for final meter reading and settlement processing.',
    },
  ];

  // Design Color Tokens matching the JSX styling exactly
  static const Color primaryBlack = Color(0xFF0F172A);
  static const Color darkGrey = Color(0xFF475569);
  static const Color mutedGrey = Color(0xFF64748B);
  static const Color cardBorder = Color(0xFFE2E8F0);
  static const Color primaryBlue = Color(0xFF3F6289);
  static const Color accentSky = Color(0xFF0284C7);

  @override
  void initState() {
    super.initState();
    _loadStoredUserData();
  }

  Future<void> _loadStoredUserData() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // Check stored JSON object 'LPGUser' first (matching JSX)
      final rawLpgUser = prefs.getString('LPGUser');
      if (rawLpgUser != null && rawLpgUser.isNotEmpty) {
        try {
          final userMap = json.decode(rawLpgUser);
          final fname = (userMap['first_name'] ?? '').toString().trim();
          final lname = (userMap['last_name'] ?? '').toString().trim();
          final fullName = '$fname $lname'.trim();
          final email = (userMap['email'] ?? '').toString().trim();
          final phone = (userMap['contactnumber'] ?? userMap['phone_number'] ?? userMap['mobile'] ?? '').toString().trim();
          final unit = (userMap['apartment_number'] ?? userMap['unit_no'] ?? userMap['flat_number'] ?? '').toString().trim();

          if (mounted) {
            setState(() {
              if (fullName.isNotEmpty) _fullNameController.text = fullName;
              if (email.isNotEmpty) _emailController.text = email;
              if (phone.isNotEmpty) _phoneController.text = phone;
              if (unit.isNotEmpty) _unitOrAccountController.text = unit;
            });
          }
          return;
        } catch (_) {}
      }

      // Fallback to individual SharedPreferences keys
      final savedEmail = prefs.getString('userEmail') ?? '';
      final savedFname = prefs.getString('firstName') ?? '';
      final savedLname = prefs.getString('lastName') ?? '';
      final fullName = '$savedFname $savedLname'.trim();
      final savedPhone = prefs.getString('contactnumber') ?? prefs.getString('phone_number') ?? '';
      final savedUnit = prefs.getString('apartment_number') ?? prefs.getString('unit_no') ?? '';

      if (mounted) {
        setState(() {
          if (fullName.isNotEmpty) _fullNameController.text = fullName;
          if (savedEmail.isNotEmpty) _emailController.text = savedEmail;
          if (savedPhone.isNotEmpty) _phoneController.text = savedPhone;
          if (savedUnit.isNotEmpty) _unitOrAccountController.text = savedUnit;
        });
      }
    } catch (e) {
      debugPrint("Error reading user from SharedPreferences: $e");
    }
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _unitOrAccountController.dispose();
    _subjectController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  void _handleCopy(String text, String key) {
    Clipboard.setData(ClipboardData(text: text));
    setState(() {
      _copiedKey = key;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied "$text" to clipboard'),
        duration: const Duration(seconds: 2),
        backgroundColor: primaryBlue,
      ),
    );
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && _copiedKey == key) {
        setState(() {
          _copiedKey = null;
        });
      }
    });
  }

  Future<void> _makePhoneCall(String phoneNumber) async {
    final Uri launchUri = Uri(scheme: 'tel', path: phoneNumber);
    try {
      if (await canLaunchUrl(launchUri)) {
        await launchUrl(launchUri);
      } else {
        _showSnackBar('Could not launch phone dialer for $phoneNumber');
      }
    } catch (_) {
      _showSnackBar('Calling $phoneNumber...');
    }
  }

  Future<void> _sendEmail(String emailAddress) async {
    final Uri launchUri = Uri(scheme: 'mailto', path: emailAddress);
    try {
      if (await canLaunchUrl(launchUri)) {
        await launchUrl(launchUri);
      } else {
        _showSnackBar('Could not launch email app for $emailAddress');
      }
    } catch (_) {
      _showSnackBar('Emailing $emailAddress...');
    }
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: primaryBlue,
      ),
    );
  }

  Future<void> _handleSubmit() async {
    if (!_formKey.currentState!.validate()) {
      _showSweetAlert(
        title: 'Required Fields',
        bodyWidget: const Text(
          'Please provide your name, email, and message.',
          style: TextStyle(fontSize: 13, color: darkGrey),
        ),
        icon: Icons.warning_amber_rounded,
        iconColor: Colors.amber.shade700,
        buttonText: 'OK',
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      final response = await http.post(
        Uri.parse('https://lpg.freesia.ae/api/v1/customerContact/send-inquiry'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'fullName': _fullNameController.text.trim(),
          'email': _emailController.text.trim(),
          'phone': _phoneController.text.trim(),
          'unitOrAccount': _unitOrAccountController.text.trim(),
          'category': _selectedCategory,
          'subject': _subjectController.text.trim(),
          'message': _messageController.text.trim(),
        }),
      );

      final data = json.decode(response.body);

      if (response.statusCode == 200 && (data['success'] == true)) {
        if (!mounted) return;
        _showSweetAlert(
          title: 'Inquiry Sent!',
          bodyWidget: Column(
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'Your inquiry has been successfully sent to '),
                    const TextSpan(
                      text: 'support.lpg@freesia.ae',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const TextSpan(text: '.\n\nA confirmation notice was also dispatched to '),
                    TextSpan(
                      text: _emailController.text.trim(),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const TextSpan(text: '.'),
                  ],
                ),
                style: const TextStyle(fontSize: 13, color: darkGrey, height: 1.4),
                textAlign: TextAlign.center,
              ),
            ],
          ),
          icon: Icons.check_circle_rounded,
          iconColor: const Color(0xFF10B981),
          buttonText: 'Done',
        );

        setState(() {
          _selectedCategory = 'General Inquiry';
          _subjectController.clear();
          _messageController.clear();
        });
      } else {
        throw Exception(data['message'] ?? 'Failed to send inquiry');
      }
    } catch (err) {
      if (!mounted) return;
      _showSweetAlert(
        title: 'Submission Error',
        bodyWidget: Column(
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: err.toString().replaceAll('Exception:', '').trim(),
                  ),
                  const TextSpan(text: '\n\nYou can also reach us directly via '),
                  const TextSpan(
                    text: 'support.lpg@freesia.ae',
                    style: TextStyle(color: accentSky, fontWeight: FontWeight.bold),
                  ),
                  const TextSpan(text: ' or dial '),
                  const TextSpan(
                    text: '8008324847',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const TextSpan(text: '.'),
                ],
              ),
              style: const TextStyle(fontSize: 13, color: darkGrey, height: 1.4),
              textAlign: TextAlign.center,
            ),
          ],
        ),
        icon: Icons.error_rounded,
        iconColor: const Color(0xFFEF4444),
        buttonText: 'OK',
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  void _showSweetAlert({
    required String title,
    required Widget bodyWidget,
    required IconData icon,
    required Color iconColor,
    required String buttonText,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        contentPadding: const EdgeInsets.all(24),
        icon: Icon(icon, color: iconColor, size: 56),
        title: Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: primaryBlack,
            fontSize: 18,
          ),
        ),
        content: bodyWidget,
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryBlue,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
            ),
            onPressed: () => Navigator.pop(ctx),
            child: Text(buttonText, style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: Colors.white,
            size: 20,
          ),
          onPressed: () {
            if (Navigator.canPop(context)) {
              Navigator.pop(context);
            } else {
              Navigator.pushReplacementNamed(context, '/profile');
            }
          },
        ),
        title: const Text(
          'Contact Customer Support',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: primaryBlue,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Page Subtitle Header (Matching JSX Header)
            Container(
              padding: const EdgeInsets.only(bottom: 16),
              margin: const EdgeInsets.only(bottom: 16),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: cardBorder)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE0F2FE),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.support_agent_rounded, size: 14, color: Color(0xFF075985)),
                            SizedBox(width: 6),
                            Text(
                              'Official Customer Support',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF075985),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        '• Freesia LPG Utility',
                        style: TextStyle(fontSize: 12, color: mutedGrey),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Contact Customer Support',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: primaryBlack,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'We\'re here to assist you with gas meter services, billings, payments, and support.',
                    style: TextStyle(fontSize: 13, color: darkGrey),
                  ),
                ],
              ),
            ),

            // Top Primary Contact Cards (3 Cards Grid matching JSX)
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth > 600;
                return isWide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: _buildPhoneCard()),
                          const SizedBox(width: 12),
                          Expanded(child: _buildEmailCard()),
                          const SizedBox(width: 12),
                          Expanded(child: _buildHoursCard()),
                        ],
                      )
                    : Column(
                        children: [
                          _buildPhoneCard(),
                          const SizedBox(height: 12),
                          _buildEmailCard(),
                          const SizedBox(height: 12),
                          _buildHoursCard(),
                        ],
                      );
              },
            ),

            const SizedBox(height: 20),

            // Send Us a Message Form Card
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: cardBorder),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: primaryBlue,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Icon(Icons.send_rounded, size: 14, color: Colors.white),
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'Send Us a Message',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: primaryBlack,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Have a question regarding your billing or gas service? Fill out the form below and our customer support team will get in touch with you.',
                      style: TextStyle(fontSize: 12, color: darkGrey),
                    ),
                    const SizedBox(height: 16),

                    // Input Fields: Full Name & Email Address
                    _buildFormField(
                      label: 'Full Name',
                      required: true,
                      child: TextFormField(
                        controller: _fullNameController,
                        style: const TextStyle(fontSize: 13, color: primaryBlack, fontWeight: FontWeight.w500),
                        decoration: _inputDecoration('e.g. John Doe'),
                        validator: (val) => (val == null || val.trim().isEmpty) ? 'Please enter your full name' : null,
                      ),
                    ),
                    const SizedBox(height: 14),

                    _buildFormField(
                      label: 'Email Address',
                      required: true,
                      child: TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        style: const TextStyle(fontSize: 13, color: primaryBlack, fontWeight: FontWeight.w500),
                        decoration: _inputDecoration('e.g. name@example.com'),
                        validator: (val) {
                          if (val == null || val.trim().isEmpty) return 'Please enter your email';
                          if (!val.contains('@')) return 'Please enter a valid email address';
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Phone Number & Apartment / Unit No
                    _buildFormField(
                      label: 'Phone Number',
                      required: false,
                      child: TextFormField(
                        controller: _phoneController,
                        keyboardType: TextInputType.phone,
                        style: const TextStyle(fontSize: 13, color: primaryBlack, fontWeight: FontWeight.w500),
                        decoration: _inputDecoration('e.g. +971 50 123 4567'),
                      ),
                    ),
                    const SizedBox(height: 14),

                    _buildFormField(
                      label: 'Apartment / Unit / Contract No.',
                      required: false,
                      child: TextFormField(
                        controller: _unitOrAccountController,
                        style: const TextStyle(fontSize: 13, color: primaryBlack, fontWeight: FontWeight.w500),
                        decoration: _inputDecoration('e.g. Apt 402, Tower A'),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Inquiry Category Dropdown
                    _buildFormField(
                      label: 'Inquiry Category',
                      required: false,
                      child: DropdownButtonFormField<String>(
                        value: _selectedCategory,
                        style: const TextStyle(fontSize: 13, color: primaryBlack, fontWeight: FontWeight.w600),
                        decoration: _inputDecoration('Select category'),
                        items: _categories.map((cat) {
                          return DropdownMenuItem(
                            value: cat,
                            child: Text(cat),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _selectedCategory = val;
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Subject Field
                    _buildFormField(
                      label: 'Subject',
                      required: false,
                      child: TextFormField(
                        controller: _subjectController,
                        style: const TextStyle(fontSize: 13, color: primaryBlack, fontWeight: FontWeight.w500),
                        decoration: _inputDecoration('Brief summary of inquiry'),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Message / Description Textarea
                    _buildFormField(
                      label: 'Message / Description',
                      required: true,
                      child: TextFormField(
                        controller: _messageController,
                        maxLines: 4,
                        style: const TextStyle(fontSize: 13, color: primaryBlack, fontWeight: FontWeight.w500),
                        decoration: _inputDecoration('Please describe your query in detail...'),
                        validator: (val) => (val == null || val.trim().isEmpty) ? 'Please describe your message' : null,
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Submit Button & Footer Link
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => _makePhoneCall('8008324847'),
                            child: const Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(text: 'Need urgent help? Call '),
                                  TextSpan(
                                    text: '8008324847',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: accentSky,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                  TextSpan(text: ' directly.'),
                                ],
                              ),
                              style: TextStyle(fontSize: 11, color: darkGrey),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: _isSubmitting ? null : _handleSubmit,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryBlue,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                            elevation: 1,
                          ),
                          child: _isSubmitting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.send_rounded, size: 14),
                                    SizedBox(width: 6),
                                    Text(
                                      'Send Message',
                                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            // Emergency Safety Protocol Box (Matching JSX Safety Box)
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: cardBorder),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  decoration: const BoxDecoration(
                    border: Border(left: BorderSide(color: Color(0xFFDC2626), width: 4)),
                  ),
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.only(bottom: 8),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: const BoxDecoration(
                          border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.shield_rounded, color: Color(0xFFDC2626), size: 20),
                            SizedBox(width: 8),
                            Text(
                              'LPG SAFETY EMERGENCY ACTION',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFB91C1C),
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Text(
                        'In the event of suspected LPG gas leakage or smelling unburnt gas:',
                        style: TextStyle(fontSize: 12, color: darkGrey, fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 12),
                      _buildSafetyStep(
                        num: '1',
                        boldText: 'Shut Off Gas Valve: ',
                        normalText: 'Immediately close isolation valve before gas meter.',
                      ),
                      const SizedBox(height: 10),
                      _buildSafetyStep(
                        num: '2',
                        boldText: 'Ventilate: ',
                        normalText: 'Open all kitchen windows and doors to allow fresh air flow.',
                      ),
                      const SizedBox(height: 10),
                      _buildSafetyStep(
                        num: '3',
                        boldText: 'No Switches: ',
                        normalText: 'Do NOT operate electrical switches, fans, or matchsticks.',
                      ),
                      const SizedBox(height: 10),
                      _buildSafetyStep(
                        num: '4',
                        boldText: 'Call Support / Civil Defense: ',
                        normalText: 'Evacuate to safe area outside and contact support or dial UAE Civil Defense at ',
                        highlightText: '997',
                      ),
                    ],
                  ),
                ),
              ),
            ),

            const SizedBox(height: 20),

            // Frequently Asked Questions (FAQ) Accordion
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: cardBorder),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Frequently Asked Questions',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: primaryBlack,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Quick answers to common questions about your LPG gas meter and bills.',
                    style: TextStyle(fontSize: 12, color: darkGrey),
                  ),
                  const SizedBox(height: 16),
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _faqs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final isOpen = _expandedFaq == index;
                      final faq = _faqs[index];
                      return Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: cardBorder),
                        ),
                        child: Column(
                          children: [
                            InkWell(
                              onTap: () {
                                setState(() {
                                  _expandedFaq = isOpen ? null : index;
                                });
                              },
                              borderRadius: BorderRadius.circular(10),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        faq['q']!,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                          color: primaryBlack,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      isOpen ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                                      color: mutedGrey,
                                      size: 20,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (isOpen)
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.only(left: 14, right: 14, bottom: 12, top: 4),
                                decoration: const BoxDecoration(
                                  border: Border(top: BorderSide(color: Color(0xFFF1F5F9))),
                                ),
                                child: Text(
                                  faq['a']!,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: darkGrey,
                                    height: 1.5,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),

            const SizedBox(height: 36),
          ],
        ),
      ),
      bottomNavigationBar: const CustomBottomNavigationBar(currentIndex: 4),
    );
  }

  // --- Helper Card Builders matching JSX UI ---

  Widget _buildPhoneCard() {
    return _buildContactCard(
      icon: Icons.phone_rounded,
      iconBg: primaryBlue,
      tag: 'Toll-Free',
      tagBg: const Color(0xFFEFF6FF),
      tagText: const Color(0xFF1E40AF),
      title: 'CUSTOMER SERVICE',
      mainText: '8008324847',
      mainTextColor: accentSky,
      subtitle: 'Direct customer support line.',
      actionButtonText: 'Call',
      actionBg: primaryBlue,
      onAction: () => _makePhoneCall('8008324847'),
      onCopy: () => _handleCopy('8008324847', 'phone'),
      isCopied: _copiedKey == 'phone',
    );
  }

  Widget _buildEmailCard() {
    return _buildContactCard(
      icon: Icons.email_rounded,
      iconBg: accentSky,
      tag: 'Email',
      tagBg: const Color(0xFFF0F9FF),
      tagText: const Color(0xFF075985),
      title: 'EMAIL SUPPORT',
      mainText: 'support.lpg@freesia.ae',
      mainTextColor: accentSky,
      subtitle: 'Official support email address.',
      actionButtonText: 'Email',
      actionBg: accentSky,
      onAction: () => _sendEmail('support.lpg@freesia.ae'),
      onCopy: () => _handleCopy('support.lpg@freesia.ae', 'email'),
      isCopied: _copiedKey == 'email',
    );
  }

  Widget _buildHoursCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: darkGrey,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.access_time_filled_rounded, size: 16, color: Colors.white),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Text(
                  'Hours',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF334155)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'WORKING HOURS',
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: mutedGrey, letterSpacing: 0.5),
          ),
          const SizedBox(height: 2),
          const Text(
            'Mon - Sat 9AM - 6PM',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: primaryBlack),
          ),
          const SizedBox(height: 2),
          const Text(
            'Office operating schedule.',
            style: TextStyle(fontSize: 11, color: darkGrey),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.only(top: 8),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xFFF1F5F9))),
            ),
            child: const Row(
              children: [
                Icon(Icons.location_on_rounded, size: 14, color: Colors.red),
                SizedBox(width: 4),
                Text(
                  'Azizi Riviera 65',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: primaryBlack),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContactCard({
    required IconData icon,
    required Color iconBg,
    required String tag,
    required Color tagBg,
    required Color tagText,
    required String title,
    required String mainText,
    required Color mainTextColor,
    required String subtitle,
    required String actionButtonText,
    required Color actionBg,
    required VoidCallback onAction,
    required VoidCallback onCopy,
    required bool isCopied,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 16, color: Colors.white),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: tagBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: tagBg.withOpacity(0.5)),
                ),
                child: Text(
                  tag,
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: tagText),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: mutedGrey, letterSpacing: 0.5),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              mainText,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: mainTextColor),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 11, color: darkGrey),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.only(top: 8),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xFFF1F5F9))),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 30,
                    child: ElevatedButton(
                      onPressed: onAction,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: actionBg,
                        foregroundColor: Colors.white,
                        padding: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                        elevation: 0,
                      ),
                      child: Text(
                        actionButtonText,
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: onCopy,
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Center(
                      child: isCopied
                          ? const Icon(Icons.check_circle_rounded, size: 14, color: Color(0xFF059669))
                          : const Icon(Icons.copy_rounded, size: 13, color: mutedGrey),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormField({
    required String label,
    required bool required,
    required Widget child,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: primaryBlack),
            ),
            if (required) ...[
              const SizedBox(width: 4),
              const Text('*', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.red)),
            ],
          ],
        ),
        const SizedBox(height: 6),
        child,
      ],
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
      fillColor: Colors.white,
      filled: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: primaryBlue, width: 1.5),
      ),
    );
  }

  Widget _buildSafetyStep({
    required String num,
    required String boldText,
    required String normalText,
    String? highlightText,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 20,
          height: 20,
          decoration: const BoxDecoration(
            color: Color(0xFFDC2626),
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Text(
              num,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: boldText, style: const TextStyle(fontWeight: FontWeight.bold, color: primaryBlack)),
                TextSpan(text: normalText),
                if (highlightText != null)
                  TextSpan(text: highlightText, style: const TextStyle(fontWeight: FontWeight.bold, color: primaryBlack)),
              ],
            ),
            style: const TextStyle(fontSize: 12, color: darkGrey, height: 1.4),
          ),
        ),
      ],
    );
  }
}
