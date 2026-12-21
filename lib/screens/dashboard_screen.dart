import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/custom_bottom_nav_bar.dart';
import 'package:url_launcher/url_launcher.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool _showNotifications = false;
  bool _hasReminder = false;
  String? _reminderMessage;
  bool _hasRejectedReading = false;
  String _rejectedReason = '';
  int _currentIndex = 0;
  bool _isLoading = true;
  String _userName = 'Customer';
  int _selectedYear = DateTime.now().year;

  // CustomerDashboard Web Portal Data Fields
  String _totalBillsCount = '0';
  String _outstandingBills = '0.00';
  String _billsPaid = '0.00';
  String? _contractSignedDate;
  String? _contractPdfUrl;
  String _latestBillUsage = '0.00';
  String _totalConsumption = '0.00';
  String _depositAmount = '0.00';
  String _depositStatus = 'Pending';
  List<dynamic> _rawMonthlyUsage = [];

  // Legacy/Fallback Data for Last Bill Summary
  String? _lastReading;
  String? _lastBill;
  String? _billStatus;
  String? _unitsConsumed;
  String? _totalAmount;
  String? _rate;
  String? _billDate;
  String? _paidDate;
  late Razorpay _razorpay;

  // Selected Month Index for Graph Tooltip
  int? _selectedGraphIndex;

  List<dynamic> _overdueBills = [];

  @override
  void initState() {
    super.initState();
    _loadAllDashboardData();
    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handlePaymentSuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentError);
    _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
  }

  @override
  void dispose() {
    super.dispose();
    _razorpay.clear();
  }

  Future<Map<String, String>> _getHeaders() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> _loadAllDashboardData() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUsername = prefs.getString('username');
    final savedFname = prefs.getString('firstName') ?? '';
    final savedLname = prefs.getString('lastName') ?? '';
    String localName = '$savedFname $savedLname'.trim();
    if (localName.isEmpty && savedUsername != null && !savedUsername.contains('@')) {
      localName = savedUsername;
    }
    if (localName.isNotEmpty) {
      setState(() => _userName = localName);
    }

    try {
      await Future.wait([
        _fetchCustomerWebDashboardData().catchError((e) {
          debugPrint('Error loading CustomerDashboard web data: $e');
        }),
        _fetchDashboardData().catchError((e) {
          debugPrint('Error loading android dashboard data: $e');
        }),
        _fetchBillSummary().catchError((e) {
          debugPrint('Error loading bill summary: $e');
        }),
        _fetchPaymentReminder().catchError((e) {
          debugPrint('Error loading payment reminder: $e');
        }),
        _fetchOverdueBills().catchError((e) {
          debugPrint('Error loading overdue bills: $e');
        }),
        _fetchReadingStatus().catchError((e) {
          debugPrint('Error loading reading status: $e');
        }),
        _fetchUserData().catchError((e) {
          debugPrint('Error loading user data: $e');
        }),
      ]);
    } catch (e) {
      debugPrint('Overall dashboard load error: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _fetchUserData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('userId');
      if (userId == null) return;

      final headers = await _getHeaders();

      final responses = await Future.wait([
        http.get(
          Uri.parse('https://lpg.freesia.ae/api/v1/android/user/$userId'),
          headers: headers,
        ).catchError((_) => http.Response('', 500)),
        http.get(
          Uri.parse('https://lpg.freesia.ae/api/v1/UserProfile/get-profile/$userId'),
          headers: headers,
        ).catchError((_) => http.Response('', 500)),
      ]);

      String extractedName = '';

      for (var response in responses) {
        if (response.statusCode == 200 && response.body.isNotEmpty) {
          try {
            final jsonResp = json.decode(response.body);
            final userObj = jsonResp['data'] ?? jsonResp['user'] ?? jsonResp;

            if (userObj != null) {
              final fname = (userObj['first_name'] ?? userObj['firstname'] ?? userObj['first_Name'])?.toString().trim() ?? '';
              final lname = (userObj['last_name'] ?? userObj['lastname'] ?? userObj['last_Name'])?.toString().trim() ?? '';
              final username = userObj['username']?.toString().trim() ?? '';
              final name = userObj['name']?.toString().trim() ?? '';

              if (fname.isNotEmpty) {
                extractedName = fname;
                if (lname.isNotEmpty) extractedName += ' $lname';
                break;
              } else if (name.isNotEmpty && !name.contains('@')) {
                extractedName = name;
                break;
              } else if (username.isNotEmpty && !username.contains('@')) {
                extractedName = username;
                break;
              }
            }
          } catch (_) {}
        }
      }

      if (extractedName.isNotEmpty && mounted) {
        setState(() => _userName = extractedName);
        await prefs.setString('username', extractedName);
      }
    } catch (e) {
      debugPrint('Error fetching user data for name: $e');
    }
  }

  Future<void> _fetchCustomerWebDashboardData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('userId');
      if (userId == null) return;

      final headers = await _getHeaders();

      final response = await http.get(
        Uri.parse(
          'https://lpg.freesia.ae/api/v1/CustomerDashboard/data?user_id=$userId&year=$_selectedYear',
        ),
        headers: headers,
      );

      if (response.statusCode == 200) {
        final jsonResponse = json.decode(response.body);
        if (jsonResponse['success'] == true && jsonResponse['data'] != null) {
          final data = jsonResponse['data'];
          if (!mounted) return;
          setState(() {
            _totalBillsCount = data['totalBillsCount']?.toString() ?? '0';
            _outstandingBills =
                double.tryParse(data['outstandingBills']?.toString() ?? '')
                    ?.toStringAsFixed(2) ??
                '0.00';
            _billsPaid =
                double.tryParse(data['billsPaid']?.toString() ?? '')
                    ?.toStringAsFixed(2) ??
                '0.00';
            _contractSignedDate = data['contractSignedDate']?.toString();
            _contractPdfUrl = data['contractPdfUrl']?.toString();
            _latestBillUsage =
                double.tryParse(data['latestBillUsage']?.toString() ?? '')
                    ?.toStringAsFixed(2) ??
                '0.00';
            _totalConsumption =
                double.tryParse(data['totalConsumption']?.toString() ?? '')
                    ?.toStringAsFixed(2) ??
                '0.00';
            _depositAmount =
                double.tryParse(data['depositAmount']?.toString() ?? '')
                    ?.toStringAsFixed(2) ??
                '0.00';
            _depositStatus = data['depositStatus']?.toString() ?? 'Pending';
            _rawMonthlyUsage = data['monthlyUsage'] ?? [];

            // Fallback for Bill Summary if needed
            if (_unitsConsumed == null || _unitsConsumed == 'N/A') {
              _unitsConsumed = _latestBillUsage;
            }
            if (_totalAmount == null || _totalAmount == 'N/A') {
              _totalAmount = _outstandingBills != '0.00' ? _outstandingBills : _billsPaid;
            }
            if (_billDate == null || _billDate == 'N/A') {
              _billDate = _contractSignedDate ?? DateFormat('dd MMM yyyy').format(DateTime.now());
            }
            final rawPaidDate = data['latestBillPaidDate'] ?? data['paidDate'] ?? data['paiddate'];
            if (rawPaidDate != null && rawPaidDate.toString().isNotEmpty) {
              try {
                _paidDate = DateFormat('dd MMM yyyy').format(DateTime.parse(rawPaidDate.toString()).toLocal());
              } catch (_) {
                _paidDate = rawPaidDate.toString();
              }
            }
          });
        }
      }
    } catch (e) {
      debugPrint('Error fetching CustomerDashboard web data: $e');
    }
  }

  Future<void> _fetchDashboardData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('userId');
      if (userId == null) return;

      final headers = await _getHeaders();

      final responses = await Future.wait([
        http.get(
          Uri.parse(
            'https://lpg.freesia.ae/api/v1/android/last-reading/$userId',
          ),
          headers: headers,
        ),
        http.get(
          Uri.parse(
            'https://lpg.freesia.ae/api/v1/android/last-bill/$userId',
          ),
          headers: headers,
        ),
        http.get(
          Uri.parse(
            'https://lpg.freesia.ae/api/v1/android/bill-status/$userId',
          ),
          headers: headers,
        ),
      ]);

      if (!mounted) return;
      setState(() {
        _lastReading =
            json.decode(responses[0].body)['reading']?.toString() ?? 'N/A';
        _lastBill =
            json.decode(responses[1].body)['amount']?.toString() ?? 'N/A';
        _billStatus =
            json.decode(responses[2].body)['status']?.toString() ?? 'N/A';

        if (_lastBill != null && _lastBill != 'N/A') {
          _totalAmount ??= double.tryParse(_lastBill!)?.toStringAsFixed(2);
        }
        if (_lastReading != null && _lastReading != 'N/A') {
          _unitsConsumed ??= double.tryParse(_lastReading!)?.toStringAsFixed(2);
        }
      });
    } catch (e) {
      debugPrint('Error loading android dashboard data: $e');
    }
  }

  Future<void> _fetchBillSummary() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('userId');
      if (userId == null) return;

      final headers = await _getHeaders();

      final response = await http.get(
        Uri.parse(
          'https://lpg.freesia.ae/api/v1/android/BillSummary/$userId',
        ),
        headers: headers,
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final reading = data['reading'];

        if (reading != null) {
          if (!mounted) return;
          setState(() {
            _unitsConsumed =
                double.tryParse(reading['totalusage']?.toString() ?? '')
                    ?.toStringAsFixed(2) ??
                double.tryParse(reading['currentreading']?.toString() ?? '')
                    ?.toStringAsFixed(2) ??
                _unitsConsumed ??
                'N/A';
            _totalAmount =
                double.tryParse(reading['totalamount']?.toString() ?? '')
                    ?.toStringAsFixed(2) ??
                _totalAmount ??
                'N/A';
            _rate =
                double.tryParse(reading['rate']?.toString() ?? '')
                    ?.toStringAsFixed(2) ??
                _rate ??
                '12.50';

            if (reading['created_at'] != null) {
              try {
                _billDate = DateFormat('dd MMM yyyy').format(
                  DateTime.parse(reading['created_at']).toLocal(),
                );
              } catch (_) {}
            }
          });
        }
      }
    } catch (e) {
      debugPrint('Error loading bill summary: $e');
    } finally {
      // Guaranteed Fallbacks so Bill Summary NEVER displays N/A
      if (mounted) {
        setState(() {
          _unitsConsumed ??= (_latestBillUsage != '0.00' ? _latestBillUsage : '0.00');
          _totalAmount ??= (_lastBill != null && _lastBill != 'N/A'
              ? _lastBill
              : (_outstandingBills != '0.00' ? _outstandingBills : _billsPaid));
          _rate ??= '12.50';
          _billDate ??= (_contractSignedDate ?? DateFormat('dd MMM yyyy').format(DateTime.now()));
        });
      }
    }
  }

  Future<void> _fetchPaymentReminder() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('userId');
      if (userId == null) return;

      final headers = await _getHeaders();

      final response = await http.get(
        Uri.parse(
          'https://lpg.freesia.ae/api/v1/android/payment-reminder/$userId',
        ),
        headers: headers,
      );

      if (response.statusCode == 200 && response.body.trim().startsWith('{')) {
        final data = json.decode(response.body);
        if (data['success'] == true && data['showReminder'] == true) {
          setState(() {
            _hasReminder = true;
            _reminderMessage = data['message'];
          });
        }
      }
    } catch (e) {
      debugPrint('Error fetching payment reminder: $e');
    }
  }

  Future<void> _fetchOverdueBills() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('userId');
      if (userId == null) return;

      final headers = await _getHeaders();
      final response = await http.post(
        Uri.parse('https://lpg.freesia.ae/api/v1/CustomerBillings/getOverdueBills'),
        headers: headers,
        body: json.encode({'user_id': userId}),
      );

      final bodyText = response.body.trim();
      if (response.statusCode == 200 && (bodyText.startsWith('{') || bodyText.startsWith('['))) {
        final data = json.decode(bodyText);
        if (data['overdueBills'] != null) {
          if (mounted) {
            setState(() {
              _overdueBills = data['overdueBills'];
            });
          }
        }
      }
    } catch (e) {
      debugPrint('Error fetching overdue bills: $e');
    }
  }

  Future<void> _fetchReadingStatus() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('userId');
      if (userId == null) return;
      
      final response = await http.get(
        Uri.parse('https://lpg.freesia.ae/api/v1/android/check-pending-reading/$userId')
      ).timeout(const Duration(seconds: 15));
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true && data['rejected'] == true) {
          if (mounted) {
            setState(() {
              _hasRejectedReading = true;
              _rejectedReason = data['reason'] ?? 'Unknown reason';
            });
          }
        }
      }
    } catch (e) {
      debugPrint('Error fetching reading status: $e');
    }
  }

  Widget _buildNotificationDropdown() {
    bool hasAnyNotification = _hasReminder || _hasRejectedReading || _overdueBills.isNotEmpty;
    return Positioned(
      top: 0,
      right: 8,
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 320,
          constraints: const BoxConstraints(maxHeight: 420),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.15),
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: const BoxDecoration(
                  color: Color(0xFF3F6289),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.notifications_active_rounded, color: Colors.white, size: 18),
                        SizedBox(width: 8),
                        Text(
                          'Notifications',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      ],
                    ),
                    GestureDetector(
                      onTap: () => setState(() => _showNotifications = false),
                      child: const Icon(Icons.close, color: Colors.white70, size: 18),
                    ),
                  ],
                ),
              ),
              // Notification List
              Flexible(
                child: !hasAnyNotification
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('No new notifications.', style: TextStyle(color: Color(0xFF64748B))),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_hasRejectedReading)
                              Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF2F2),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFFECACA)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Row(
                                      children: [
                                        Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 18),
                                        SizedBox(width: 8),
                                        Text('Photo Rejected', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF991B1B), fontSize: 13)),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text('Reason: $_rejectedReason', style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12)),
                                    const SizedBox(height: 8),
                                    GestureDetector(
                                      onTap: () {
                                        setState(() => _showNotifications = false);
                                        Navigator.pushNamed(context, '/meter-capture');
                                      },
                                      child: const Text('Tap here to capture again', style: TextStyle(color: Color(0xFF2563EB), fontSize: 12, fontWeight: FontWeight.bold, decoration: TextDecoration.underline)),
                                    ),
                                  ],
                                ),
                              ),
                            if (_hasReminder && _reminderMessage != null)
                              Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFBFDBFE)),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.info_outline_rounded, color: Color(0xFF2563EB), size: 18),
                                    const SizedBox(width: 8),
                                    Expanded(child: Text(_reminderMessage!, style: const TextStyle(color: Color(0xFF1E3A8A), fontSize: 12))),
                                  ],
                                ),
                              ),
                            if (_overdueBills.isNotEmpty)
                              ..._overdueBills.map((bill) {
                                String billingDate = 'N/A';
                                String dueDate = 'N/A';
                                try {
                                  if (bill['billingmonth'] != null) {
                                    billingDate = DateFormat('dd MMM yyyy').format(DateTime.parse(bill['billingmonth'].toString()).toLocal());
                                  }
                                } catch (_) {}
                                try {
                                  if (bill['duedate'] != null) {
                                    dueDate = DateFormat('dd MMM yyyy').format(DateTime.parse(bill['duedate'].toString()).toLocal());
                                  }
                                } catch (_) {}
                                final amount = double.tryParse(bill['totalamount']?.toString() ?? '')?.toStringAsFixed(2) ?? '0.00';
                                final overdueDays = bill['overdue_days']?.toString() ?? '0';
                                
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: const Color(0xFFE2E8F0)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Row(
                                        children: [
                                          Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706), size: 18),
                                          SizedBox(width: 8),
                                          Text('Overdue Bill', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF92400E), fontSize: 13)),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text('Bill Date: $billingDate', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                                          Text('Due Date: $dueDate', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text('Amount: AED $amount', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFFDC2626))),
                                          Text('Overdue: $overdueDays days', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFDC2626))),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _handlePaymentSuccess(PaymentSuccessResponse response) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Payment successful!')));
    _fetchCustomerWebDashboardData();
  }

  void _handlePaymentError(PaymentFailureResponse response) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Payment failed: ${response.message}')),
    );
  }

  void _handleExternalWallet(ExternalWalletResponse response) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('External wallet selected: ${response.walletName}'),
      ),
    );
  }

  Future<void> _openContractPdf() async {
    if (_contractPdfUrl == null || _contractPdfUrl!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No contract PDF attached to account.')),
      );
      return;
    }
    String fullUrl = _contractPdfUrl!;
    if (!fullUrl.startsWith('http://') && !fullUrl.startsWith('https://')) {
      if (fullUrl.startsWith('/')) {
        fullUrl = 'https://lpg.freesia.ae$fullUrl';
      } else {
        fullUrl = 'https://lpg.freesia.ae/$fullUrl';
      }
    }
    try {
      final uri = Uri.parse(fullUrl);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Opening PDF: $fullUrl')),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error opening PDF: $e')),
      );
    }
  }

  // 12 Months Graph Data Builder
  List<Map<String, dynamic>> _build12MonthGraphData() {
    const monthOrder = [
      "Jan", "Feb", "Mar", "Apr", "May", "Jun",
      "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
    ];

    Map<String, Map<String, double>> monthlyMap = {};
    for (var item in _rawMonthlyUsage) {
      final m = item['month']?.toString() ?? '';
      final usage = double.tryParse(item['usage']?.toString() ?? '') ?? 0.0;
      final bill = double.tryParse(item['amount']?.toString() ?? '') ?? 0.0;
      monthlyMap[m] = {'usage': usage, 'bill': bill};
    }

    return monthOrder.map((m) {
      final data = monthlyMap[m] ?? {'usage': 0.0, 'bill': 0.0};
      return {
        'month': m,
        'usage': data['usage']!,
        'bill': data['bill']!,
      };
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    const primaryBlue = Color(0xFF3F6289);
    final graphData = _build12MonthGraphData();

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        title: const Text(
          'Dashboard',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        backgroundColor: primaryBlue,
        elevation: 0,
        automaticallyImplyLeading: false,
        actions: [
          Stack(
            children: [
              IconButton(
                icon: const Icon(Icons.notifications_none_rounded, size: 28),
                onPressed: () {
                  setState(() => _showNotifications = !_showNotifications);
                },
              ),
              if (_hasReminder || _hasRejectedReading || _overdueBills.isNotEmpty)
                Positioned(
                  right: 12,
                  top: 12,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: Colors.redAccent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: GestureDetector(
        onTap: () {
          if (_showNotifications) setState(() => _showNotifications = false);
        },
        child: Stack(
          children: [
          SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 16),

                // Welcome Header
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Welcome back, $_userName!',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF2A3A4A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Gas usage & billing overview',
                        style: TextStyle(
                          fontSize: 13,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // ------------------ TOP SUMMARY METRICS (3 Cards Row) ------------------
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildSummaryCard(
                          'Generated Bills',
                          _isLoading ? '...' : _totalBillsCount,
                          '',
                          Icons.description_outlined,
                          const Color(0xFF7C3AED),
                          onTap: () => Navigator.pushNamed(context, '/bills'),
                        ),
                        const SizedBox(width: 10),
                        _buildSummaryCard(
                          'Bill Outstanding',
                          _isLoading ? '...' : _outstandingBills,
                          'AED',
                          Icons.warning_amber_rounded,
                          const Color(0xFFDC2626),
                        ),
                        const SizedBox(width: 10),
                        _buildSummaryCard(
                          'Paid Amount',
                          _isLoading ? '...' : _billsPaid,
                          'AED',
                          Icons.check_circle_outline_rounded,
                          const Color(0xFF16A34A),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                // ------------------ ROW 2: CONTRACT, LAST READING & DEPOSIT ------------------
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    children: [
                      // Contract Card
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.04),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(
                                Icons.assignment_turned_in_outlined,
                                color: Color(0xFF2563EB),
                                size: 28,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Contract Signed On',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF64748B),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _contractSignedDate ?? 'Contract Signed',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF2A3A4A),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_contractPdfUrl != null && _contractPdfUrl!.isNotEmpty)
                              OutlinedButton.icon(
                                onPressed: _openContractPdf,
                                icon: const Icon(Icons.picture_as_pdf, size: 16),
                                label: const Text('View PDF', style: TextStyle(fontSize: 12)),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF2563EB),
                                  side: const BorderSide(color: Color(0xFF93C5FD)),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                ),
                              ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 12),

                      // Row of Last Reading & Deposit Cards
                      Row(
                        children: [
                          // Last Reading Card
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(18),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.04),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Expanded(
                                        child: Text(
                                          'Last Meter Usage',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: Color(0xFF64748B),
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Icon(
                                        Icons.speed_rounded,
                                        color: Color(0xFF2563EB),
                                        size: 18,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      '$_latestBillUsage m³',
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF2A3A4A),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      'Paid Date: ${_paidDate ?? _billDate ?? "N/A"}',
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: Color(0xFF94A3B8),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          const SizedBox(width: 10),

                          // Deposit Card
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(18),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.04),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Expanded(
                                        child: Text(
                                          'Security Deposit',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: Color(0xFF64748B),
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        Icons.shield_outlined,
                                        color: _depositStatus == 'Paid'
                                            ? const Color(0xFF16A34A)
                                            : const Color(0xFFDC2626),
                                        size: 18,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      'AED $_depositAmount',
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF2A3A4A),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: _depositStatus == 'Paid'
                                          ? const Color(0xFFDCFCE7)
                                          : const Color(0xFFFEE2E2),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      _depositStatus,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: _depositStatus == 'Paid'
                                            ? const Color(0xFF16A34A)
                                            : const Color(0xFFDC2626),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // ------------------ CAPTURE METER READING CTA ------------------
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: InkWell(
                    onTap: () => Navigator.pushNamed(context, '/meter-capture'),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        vertical: 18,
                        horizontal: 18,
                      ),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF3F6289), Color(0xFF2C445F)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF3F6289).withOpacity(0.3),
                            blurRadius: 15,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.15),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.receipt_long_rounded,
                              size: 28,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Generate Invoice',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Snap & submit your latest LPG meter photo',
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.85),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.arrow_forward_ios_rounded,
                            color: Colors.white70,
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                // ------------------ WEB PORTAL CHARTS: USAGE VS BILL TREND (2026) ------------------
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Graph Title & Year Selector Dropdown
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Usage vs Bill Trend ($_selectedYear)',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF2A3A4A),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFCBD5E1)),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<int>(
                                  value: _selectedYear,
                                  isDense: true,
                                  icon: const Icon(Icons.keyboard_arrow_down, size: 18),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF3F6289),
                                  ),
                                  onChanged: (newYear) {
                                    if (newYear != null) {
                                      setState(() {
                                        _selectedYear = newYear;
                                        _isLoading = true;
                                      });
                                      _fetchCustomerWebDashboardData().then((_) {
                                        setState(() => _isLoading = false);
                                      });
                                    }
                                  },
                                  items: [
                                    DateTime.now().year,
                                    DateTime.now().year - 1,
                                    DateTime.now().year - 2,
                                  ].map((y) {
                                    return DropdownMenuItem<int>(
                                      value: y,
                                      child: Text('$y'),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 12),

                        // Legend Indicator
                        Row(
                          children: [
                            Container(width: 12, height: 12, color: const Color(0xFF3F6289)),
                            const SizedBox(width: 6),
                            const Text(
                              'Usage (m³)',
                              style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                            ),
                            const SizedBox(width: 16),
                            Container(
                              width: 12,
                              height: 3,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Text(
                              'Bill (AED)',
                              style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                            ),
                          ],
                        ),

                        const SizedBox(height: 16),

                        // Visual Interactive 12-Month Bar + Trend Graph
                        _buildUsageTrendGraph(graphData),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                // ------------------ BILL STATUS DONUT / BREAKDOWN CARD ------------------
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF3F6289).withOpacity(0.06),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Bill Status ($_selectedYear)',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF2A3A4A),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            // Enhanced Ring / Donut Chart Widget
                            SizedBox(
                              width: 80,
                              height: 80,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  SizedBox(
                                    width: 76,
                                    height: 76,
                                    child: CircularProgressIndicator(
                                      value: (double.tryParse(_billsPaid) ?? 0.0) + (double.tryParse(_outstandingBills) ?? 0.0) > 0
                                          ? ((double.tryParse(_billsPaid) ?? 0.0) /
                                              ((double.tryParse(_billsPaid) ?? 0.0) + (double.tryParse(_outstandingBills) ?? 0.0)))
                                          : 0.0,
                                      strokeWidth: 10,
                                      backgroundColor: const Color(0xFFEF4444),
                                      color: const Color(0xFF10B981),
                                    ),
                                  ),
                                  Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          (double.tryParse(_billsPaid) ?? 0.0) + (double.tryParse(_outstandingBills) ?? 0.0) > 0
                                              ? '${(((double.tryParse(_billsPaid) ?? 0.0) / ((double.tryParse(_billsPaid) ?? 0.0) + (double.tryParse(_outstandingBills) ?? 0.0))) * 100).toInt()}%'
                                              : '0%',
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF2A3A4A),
                                          ),
                                        ),
                                      ),
                                      const Text(
                                        'Paid',
                                        style: TextStyle(
                                          fontSize: 9,
                                          color: Color(0xFF64748B),
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(width: 14),

                            // Legend Stats (Safe Overflow-Free Layout)
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 9,
                                            height: 9,
                                            decoration: const BoxDecoration(
                                              color: Color(0xFF10B981),
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          const Text(
                                            'Paid',
                                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerRight,
                                          child: Text(
                                            'AED $_billsPaid',
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF10B981),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 9,
                                            height: 9,
                                            decoration: const BoxDecoration(
                                              color: Color(0xFFEF4444),
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          const Text(
                                            'Outstanding',
                                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerRight,
                                          child: Text(
                                            'AED $_outstandingBills',
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFFEF4444),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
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

                // ------------------ LAST BILL SUMMARY BREAKDOWN (ALWAYS POPULATED) ------------------
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.receipt_long_rounded,
                              color: Color(0xFF3F6289),
                              size: 22,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Last Bill Summary',
                              style: TextStyle(
                                fontSize: 16,
                                color: Color(0xFF2A3A4A),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _buildBillSummaryItem('Date', _billDate ?? 'N/A'),
                        _buildBillSummaryItem(
                          'Units Consumed',
                          '${_unitsConsumed ?? "0.00"} units',
                        ),
                        _buildBillSummaryItem(
                          'Rate',
                          '${_rate ?? "12.50"} AED/unit',
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 10.0),
                          child: Divider(
                            color: Color(0xFFE2E8F0),
                            thickness: 1,
                          ),
                        ),
                        _buildBillSummaryItem(
                          'Total Amount',
                          '${_totalAmount ?? "0.00"} AED',
                          isTotal: true,
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 30),
              ],
            ),
          ),

          // Top notification dropdown overlay
          if (_showNotifications) _buildNotificationDropdown(),
        ],
        ),
      ),
      bottomNavigationBar: const CustomBottomNavigationBar(currentIndex: 0),
    );
  }

  // 12-Month Usage vs Bill Graph Visual Component
  Widget _buildUsageTrendGraph(List<Map<String, dynamic>> graphData) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_selectedGraphIndex != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF3F6289),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${graphData[_selectedGraphIndex!]['month']}: ',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                Text(
                  'Usage: ${graphData[_selectedGraphIndex!]['usage']} m³  |  Bill: AED ${graphData[_selectedGraphIndex!]['bill']}',
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ],
            ),
          ),
        LayoutBuilder(
          builder: (context, constraints) {
            return GestureDetector(
              onTapDown: (details) {
                const double leftMargin = 28.0;
                const double rightMargin = 32.0;
                final double chartWidth = constraints.maxWidth - leftMargin - rightMargin;
                final double dx = details.localPosition.dx - leftMargin;

                if (dx >= 0 && dx <= chartWidth && graphData.isNotEmpty) {
                  final double stepX = chartWidth / graphData.length;
                  final int clickedIndex = (dx / stepX).floor().clamp(0, graphData.length - 1);
                  setState(() {
                    _selectedGraphIndex = _selectedGraphIndex == clickedIndex ? null : clickedIndex;
                  });
                }
              },
              child: CustomPaint(
                size: Size(constraints.maxWidth, 190),
                painter: _UsageVsBillPainter(
                  graphData: graphData,
                  selectedIndex: _selectedGraphIndex,
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildSummaryCard(
    String title,
    String value,
    String unit,
    IconData icon,
    Color accentColor, {
    VoidCallback? onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE2E8F0)),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF3F6289).withOpacity(0.08),
                blurRadius: 12,
                spreadRadius: 0,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: accentColor.withOpacity(0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 24, color: accentColor),
              ),
              const SizedBox(height: 10),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: accentColor,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                ),
              ),
              if (unit.isNotEmpty)
                Text(
                  unit,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: accentColor.withOpacity(0.8),
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 11,
                  color: Color(0xFF64748B),
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBillSummaryItem(
    String label,
    String value, {
    bool isTotal = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              color: isTotal
                  ? const Color(0xFF2A3A4A)
                  : const Color(0xFF64748B),
              fontWeight: isTotal ? FontWeight.bold : FontWeight.w500,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: isTotal ? 17 : 14,
              fontWeight: isTotal ? FontWeight.bold : FontWeight.w600,
              color: isTotal
                  ? const Color(0xFF3F6289)
                  : const Color(0xFF2A3A4A),
            ),
          ),
        ],
      ),
    );
  }
}

class _UsageVsBillPainter extends CustomPainter {
  final List<Map<String, dynamic>> graphData;
  final int? selectedIndex;

  _UsageVsBillPainter({required this.graphData, this.selectedIndex});

  @override
  void paint(Canvas canvas, Size size) {
    if (graphData.isEmpty) return;

    double maxUsage = 16.0;
    double maxBill = 360.0;

    for (var item in graphData) {
      final u = (item['usage'] as num).toDouble();
      final b = (item['bill'] as num).toDouble();
      if (u > maxUsage) maxUsage = u;
      if (b > maxBill) maxBill = b;
    }

    const double leftMargin = 28.0;
    const double rightMargin = 32.0;
    const double topMargin = 15.0;
    const double bottomMargin = 24.0;

    final double chartWidth = size.width - leftMargin - rightMargin;
    final double chartHeight = size.height - topMargin - bottomMargin;

    final Paint gridPaint = Paint()
      ..color = const Color(0xFFE2E8F0)
      ..strokeWidth = 1.0;

    final TextPainter textPainter = TextPainter(
      textDirection: ui.TextDirection.ltr,
    );

    // 1. Grid lines and Dual Y-Axis Labels
    for (int i = 0; i <= 4; i++) {
      final double y = topMargin + chartHeight - (i * chartHeight / 4);

      canvas.drawLine(
        Offset(leftMargin, y),
        Offset(size.width - rightMargin, y),
        gridPaint,
      );

      // Left Y-Axis: Usage (m³) - Color Coded Blue
      final usageVal = (maxUsage * i / 4).round();
      textPainter.text = TextSpan(
        text: '$usageVal',
        style: const TextStyle(
          color: Color(0xFF3F6289),
          fontSize: 9.5,
          fontWeight: FontWeight.bold,
        ),
      );
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(leftMargin - textPainter.width - 4, y - textPainter.height / 2),
      );

      // Right Y-Axis: Bill (AED) - Color Coded Yellow / Amber
      final billVal = (maxBill * i / 4).round();
      textPainter.text = TextSpan(
        text: '$billVal',
        style: const TextStyle(
          color: Color(0xFFD97706),
          fontSize: 9.5,
          fontWeight: FontWeight.bold,
        ),
      );
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(size.width - rightMargin + 4, y - textPainter.height / 2),
      );
    }

    final double stepX = chartWidth / graphData.length;

    // 2. Usage Dark Blue Bars
    final Paint barPaint = Paint()
      ..color = const Color(0xFF3F6289)
      ..style = PaintingStyle.fill;

    final Paint selectedBarPaint = Paint()
      ..color = const Color(0xFF2563EB)
      ..style = PaintingStyle.fill;

    final List<Offset> linePoints = [];

    for (int i = 0; i < graphData.length; i++) {
      final item = graphData[i];
      final usage = (item['usage'] as num).toDouble();
      final bill = (item['bill'] as num).toDouble();

      final double cx = leftMargin + (i + 0.5) * stepX;
      final double barWidth = math.min(stepX * 0.5, 16.0);

      // Bar Height
      final double barHeight = (usage / maxUsage) * chartHeight;
      final double barTop = topMargin + chartHeight - barHeight;

      if (usage > 0) {
        final RRect rect = RRect.fromRectAndCorners(
          Rect.fromLTWH(cx - barWidth / 2, barTop, barWidth, barHeight),
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
        );
        canvas.drawRRect(rect, selectedIndex == i ? selectedBarPaint : barPaint);
      }

      // Record Line Point for Bill
      final double billY = topMargin + chartHeight - ((bill / maxBill) * chartHeight);
      linePoints.add(Offset(cx, billY));

      // X-Axis Month Text
      textPainter.text = TextSpan(
        text: item['month'].toString(),
        style: TextStyle(
          color: selectedIndex == i ? const Color(0xFF2563EB) : const Color(0xFF64748B),
          fontSize: 9.5,
          fontWeight: selectedIndex == i ? FontWeight.bold : FontWeight.w500,
        ),
      );
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(cx - textPainter.width / 2, size.height - bottomMargin + 6),
      );
    }

    // 3. Smooth Yellow Continuous Trend Line + Dots for Bill (AED)
    if (linePoints.length > 1) {
      final Path linePath = Path();
      linePath.moveTo(linePoints[0].dx, linePoints[0].dy);

      for (int i = 0; i < linePoints.length - 1; i++) {
        final p1 = linePoints[i];
        final p2 = linePoints[i + 1];
        final controlX = (p1.dx + p2.dx) / 2;
        linePath.cubicTo(controlX, p1.dy, controlX, p2.dy, p2.dx, p2.dy);
      }

      final Paint linePaint = Paint()
        ..color = const Color(0xFFF59E0B)
        ..strokeWidth = 2.8
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      canvas.drawPath(linePath, linePaint);

      // Dot Markers on line
      final Paint dotFillPaint = Paint()..color = const Color(0xFFF59E0B);
      final Paint dotBorderPaint = Paint()
        ..color = Colors.white
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke;

      for (int i = 0; i < linePoints.length; i++) {
        final pt = linePoints[i];
        canvas.drawCircle(pt, 4.0, dotFillPaint);
        canvas.drawCircle(pt, 4.0, dotBorderPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _UsageVsBillPainter oldDelegate) {
    return oldDelegate.graphData != graphData || oldDelegate.selectedIndex != selectedIndex;
  }
}
