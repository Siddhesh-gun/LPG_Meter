import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../widgets/custom_bottom_nav_bar.dart';

class BillsScreen extends StatefulWidget {
  const BillsScreen({super.key});

  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> {
  // Top Tab Index: 0 -> Pending Bills, 1 -> Previous Bills
  int _selectedTab = 0;

  // ---------------- PENDING BILLS STATE (Payment.jsx) ----------------
  bool _isLoadingPending = true;
  List<dynamic> _pendingBills = [];
  List<dynamic> _filteredPendingBills = [];
  final TextEditingController _pendingSearchController = TextEditingController();
  double _totalPendingAmount = 0.0;

  // ---------------- PREVIOUS BILLS STATE (OldBills.jsx) ----------------
  bool _isLoadingPrevious = true;
  List<dynamic> _previousBills = [];
  List<dynamic> _filteredPreviousBills = [];
  final TextEditingController _previousSearchController = TextEditingController();
  DateTime? _fromDate;
  DateTime? _toDate;
  String _statusFilter = 'all';

  // Razorpay Instance
  late Razorpay _razorpay;

  @override
  void initState() {
    super.initState();
    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handlePaymentSuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentError);
    _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);

    _fetchPendingBills();
    _fetchPreviousBills();
  }

  @override
  void dispose() {
    _pendingSearchController.dispose();
    _previousSearchController.dispose();
    _razorpay.clear();
    super.dispose();
  }

  Future<Map<String, String>> _getHeaders() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  // ---------------- 1. FETCH PENDING BILLS (api/v1/CustomerBillings/PaymentData) ----------------
  Future<void> _fetchPendingBills() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('userId');
      if (userId == null) {
        if (mounted) setState(() => _isLoadingPending = false);
        return;
      }

      final headers = await _getHeaders();
      final response = await http.post(
        Uri.parse('https://lpg.freesia.ae/api/v1/CustomerBillings/PaymentData'),
        headers: headers,
        body: json.encode({'user_id': userId}),
      );

      final bodyText = response.body.trim();
      if (response.statusCode == 200 && (bodyText.startsWith('{') || bodyText.startsWith('['))) {
        final data = json.decode(bodyText);
        final rawList = (data is Map && data.containsKey('payment'))
            ? (data['payment'] as List<dynamic>? ?? [])
            : (data is List ? data : []);

        final processed = rawList.map((item) {
          return {
            'billid': item['billid'],
            'customerid': item['customerid'],
            'customername': item['customername']?.toString() ?? '',
            'propertynumber': item['propertynumber']?.toString() ?? '',
            'towername': item['towername']?.toString() ?? '',
            'billingmonth': item['billingmonth']?.toString() ?? '',
            'current_amount': double.tryParse(item['current_amount']?.toString() ?? '') ?? 0.0,
            'previous_amount': double.tryParse(item['previous_amount']?.toString() ?? '') ?? 0.0,
            'total_due': double.tryParse(item['total_due']?.toString() ?? '') ?? 0.0,
            'paidstatus': item['paidstatus']?.toString() ?? 'Pending',
            'pdfurl': item['pdfurl']?.toString() ?? '',
            'created_at': item['created_at']?.toString() ?? '',
            'due_date': item['due_date']?.toString() ?? '',
          };
        }).toList();

        if (!mounted) return;
        setState(() {
          _pendingBills = processed;
          _applyPendingFilter();
          _isLoadingPending = false;
        });
      } else {
        debugPrint('Pending bills API response status: ${response.statusCode}');
        if (mounted) setState(() => _isLoadingPending = false);
      }
    } catch (e) {
      debugPrint('Error fetching pending bills: $e');
      if (mounted) setState(() => _isLoadingPending = false);
    }
  }

  void _applyPendingFilter() {
    final query = _pendingSearchController.text.trim().toLowerCase();
    List<dynamic> list = List.from(_pendingBills);

    if (query.isNotEmpty) {
      list = list.where((item) {
        final month = (item['billingmonth']?.toString() ?? '').toLowerCase();
        final tower = (item['towername']?.toString() ?? '').toLowerCase();
        final prop = (item['propertynumber']?.toString() ?? '').toLowerCase();
        final name = (item['customername']?.toString() ?? '').toLowerCase();
        final createdAt = (item['created_at']?.toString() ?? '').toLowerCase();
        final dueDate = (item['due_date']?.toString() ?? '').toLowerCase();
        final billId = (item['billid']?.toString() ?? '').toLowerCase();

        final doubleDue = (item['total_due'] as double? ?? 0.0);
        final dueRaw = doubleDue.toString();
        final dueFixed = doubleDue.toStringAsFixed(2);
        final dueInt = doubleDue.toInt().toString();

        return month.contains(query) ||
            tower.contains(query) ||
            prop.contains(query) ||
            name.contains(query) ||
            createdAt.contains(query) ||
            dueDate.contains(query) ||
            billId.contains(query) ||
            dueRaw.contains(query) ||
            dueFixed.contains(query) ||
            dueInt.contains(query);
      }).toList();
    }

    double sum = 0.0;
    for (var item in list) {
      sum += (item['total_due'] as double? ?? 0.0);
    }

    setState(() {
      _filteredPendingBills = list;
      _totalPendingAmount = sum;
    });
  }

  // ---------------- 2. FETCH PREVIOUS BILLS (api/v1/CustomerBillings/getAllBills) ----------------
  Future<void> _fetchPreviousBills() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('userId');
      if (userId == null) {
        if (mounted) setState(() => _isLoadingPrevious = false);
        return;
      }

      final headers = await _getHeaders();
      final response = await http.post(
        Uri.parse('https://lpg.freesia.ae/api/v1/CustomerBillings/getAllBills'),
        headers: headers,
        body: json.encode({
          'user_id': userId,
          'fromDate': _fromDate != null ? DateFormat('yyyy-MM-dd').format(_fromDate!) : '',
          'toDate': _toDate != null ? DateFormat('yyyy-MM-dd').format(_toDate!) : '',
          'status': _statusFilter,
        }),
      );

      final bodyText = response.body.trim();
      if (response.statusCode == 200 && (bodyText.startsWith('{') || bodyText.startsWith('['))) {
        final data = json.decode(bodyText);
        final rawList = (data is Map && data.containsKey('bills'))
            ? (data['bills'] as List<dynamic>? ?? [])
            : (data is List ? data : []);

        final processed = rawList.map((item) {
          final totalAmount = double.tryParse(item['totalamount']?.toString() ?? '') ??
              double.tryParse(item['total_due']?.toString() ?? '') ??
              double.tryParse(item['amount']?.toString() ?? '') ??
              double.tryParse(item['current_amount']?.toString() ?? '') ?? 0.0;
          final rawStatus = item['paidstatus']?.toString() ?? item['status']?.toString() ?? item['payment_status']?.toString() ?? '';
          final paidDate = item['paiddate']?.toString() ?? '';
          String status = rawStatus;
          if (status.isEmpty || status.toLowerCase() == 'null') {
            status = (paidDate.isNotEmpty && paidDate.toLowerCase() != 'null') ? 'Paid' : 'Paid';
          }
          return {
            'billid': item['billid'],
            'firstname': item['firstname']?.toString() ?? '',
            'lastname': item['lastname']?.toString() ?? '',
            'contactnumber': item['contactnumber']?.toString() ?? '',
            'propertynumber': item['propertynumber']?.toString() ?? '',
            'towername': item['towername']?.toString() ?? '',
            'billingmonth': item['billingmonth']?.toString() ?? '',
            'totalamount': totalAmount,
            'paidstatus': status,
            'paiddate': paidDate,
            'pdfurl': item['pdfurl']?.toString() ?? '',
            'created_at': item['created_at']?.toString() ?? '',
          };
        }).toList();

        if (!mounted) return;
        setState(() {
          _previousBills = processed;
          _applyPreviousFilter();
          _isLoadingPrevious = false;
        });
      } else {
        debugPrint('Previous bills API response status: ${response.statusCode}');
        if (mounted) setState(() => _isLoadingPrevious = false);
      }
    } catch (e) {
      debugPrint('Error fetching previous bills: $e');
      if (mounted) setState(() => _isLoadingPrevious = false);
    }
  }

  void _applyPreviousFilter() {
    final query = _previousSearchController.text.trim().toLowerCase();
    List<dynamic> list = List.from(_previousBills);

    if (query.isNotEmpty) {
      list = list.where((item) {
        final rawPaid = item['paiddate']?.toString() ?? '';
        final rawMonth = item['billingmonth']?.toString() ?? '';
        final cardDate = _formatDate(rawPaid.isNotEmpty && rawPaid.toLowerCase() != 'null' ? rawPaid : rawMonth).toLowerCase();

        final tower = (item['towername']?.toString() ?? '').toLowerCase();
        final prop = (item['propertynumber']?.toString() ?? '').toLowerCase();
        final name = '${item['firstname'] ?? ''} ${item['lastname'] ?? ''}'.toLowerCase();
        final billId = (item['billid']?.toString() ?? '').toLowerCase();

        final doubleAmt = (item['totalamount'] as double? ?? 0.0);
        final amtRaw = doubleAmt.toString();
        final amtFixed = doubleAmt.toStringAsFixed(2);
        final amtInt = doubleAmt.toInt().toString();

        return cardDate.contains(query) ||
            tower.contains(query) ||
            prop.contains(query) ||
            name.contains(query) ||
            billId.contains(query) ||
            amtRaw.contains(query) ||
            amtFixed.contains(query) ||
            amtInt.contains(query);
      }).toList();
    }

    setState(() {
      _filteredPreviousBills = list;
    });
  }

  // ---------------- ACTIONS ----------------
  Future<void> _openPdf(String pdfUrl) async {
    if (pdfUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No PDF available for this bill.')),
      );
      return;
    }
    try {
      final uri = Uri.parse(pdfUrl);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error opening PDF: $e')),
        );
      }
    }
  }

  Future<void> _startOnlinePayment(double amount, dynamic billId, {String type = "billing", List<dynamic>? ids}) async {
    if (amount <= 0) return;

    try {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: const Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: Color(0xFF3F6289)),
                SizedBox(height: 16),
                Text(
                  'Connecting to Payment Gateway...',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF2A3A4A)),
                ),
              ],
            ),
          ),
        ),
      );

      final prefs = await SharedPreferences.getInstance();
      final userEmail = prefs.getString('userEmail') ?? 'customer@example.com';
      final savedUsername = prefs.getString('username') ?? 'Customer';

      final headers = await _getHeaders();
      final Map<String, dynamic> requestBody = {
        'type': type,
        'amount': amount,
        'customerName': savedUsername,
        'email': userEmail,
      };

      if (type == "bulk_billing" && ids != null) {
        requestBody['ids'] = ids;
      } else {
        requestBody['id'] = billId;
      }

      final response = await http.post(
        Uri.parse('https://lpg.freesia.ae/api/v1/customerPayments/createPaymentForCustomer'),
        headers: headers,
        body: json.encode(requestBody),
      );

      if (mounted) Navigator.pop(context); // Close loading dialog

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true && data['gatewayUrl'] != null && data['params'] != null) {
          final gatewayUrl = data['gatewayUrl'].toString();
          final Map<String, dynamic> paramsMap = Map<String, dynamic>.from(data['params']);
          final String invNo = data['invoiceNo']?.toString() ?? billId.toString();

          _openPaymentWebView(gatewayUrl, paramsMap, invNo, type);
        } else {
          _showFailureDialog(
            invoice: billId.toString(),
            reason: data['message'] ?? 'Payment initiation failed',
            type: type,
          );
        }
      } else {
        _showFailureDialog(
          invoice: billId.toString(),
          reason: 'Server error ${response.statusCode}',
          type: type,
        );
      }
    } catch (e) {
      if (mounted && Navigator.canPop(context)) Navigator.pop(context);
      _showFailureDialog(
        invoice: billId.toString(),
        reason: 'Error connecting to payment gateway: $e',
        type: type,
      );
    }
  }

  void _openPaymentWebView(String gatewayUrl, Map<String, dynamic> paramsMap, String defaultInvoice, String type) {
    final StringBuffer formInputs = StringBuffer();
    paramsMap.forEach((key, value) {
      final valStr = value?.toString().replaceAll('"', '&quot;') ?? '';
      formInputs.writeln('<input type="hidden" name="$key" value="$valStr" />');
    });

    final String htmlContent = '''
<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; display: flex; flex-direction: column; justify-content: center; align-items: center; height: 100vh; margin: 0; background: #F5F7FA; color: #2A3A4A; }
    .spinner { border: 4px solid #E2E8F0; border-top: 4px solid #3F6289; border-radius: 50%; width: 44px; height: 44px; animation: spin 1s linear infinite; margin-bottom: 20px; }
    @keyframes spin { 0% { transform: rotate(0deg); } 100% { transform: rotate(360deg); } }
  </style>
</head>
<body>
  <div class="spinner"></div>
  <p style="font-weight: 600; font-size: 15px;">Connecting to Secure Payment Gateway...</p>
  <form id="ipgForm" method="POST" action="$gatewayUrl">
    $formInputs
  </form>
  <script>
    document.getElementById('ipgForm').submit();
  </script>
</body>
</html>
''';

    late final WebViewController controller;
    bool isHandled = false;

    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (String url) {
            _checkPaymentRedirect(url, defaultInvoice, (status, invoice, amount, txid, reason, pType) {
              if (!isHandled) {
                isHandled = true;
                Navigator.pop(context); // Close WebView screen
                if (status == 'success') {
                  _showSuccessDialog(invoice: invoice, amount: amount, txid: txid, type: pType);
                } else {
                  _showFailureDialog(invoice: invoice, reason: reason, type: pType);
                }
              }
            });
          },
          onUrlChange: (UrlChange change) {
            if (change.url != null) {
              _checkPaymentRedirect(change.url!, defaultInvoice, (status, invoice, amount, txid, reason, pType) {
                if (!isHandled) {
                  isHandled = true;
                  Navigator.pop(context); // Close WebView screen
                  if (status == 'success') {
                    _showSuccessDialog(invoice: invoice, amount: amount, txid: txid, type: pType);
                  } else {
                    _showFailureDialog(invoice: invoice, reason: reason, type: pType);
                  }
                }
              });
            }
          },
        ),
      )
      ..loadHtmlString(htmlContent);

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: const Text('Payment Gateway', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            backgroundColor: const Color(0xFF3F6289),
            elevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          body: WebViewWidget(controller: controller),
        ),
      ),
    );
  }

  void _checkPaymentRedirect(String url, String defaultInvoice, Function(String status, String invoice, String amount, String txid, String reason, String type) callback) {
    if (url.contains('PaymentSuccessForCustomer') || url.contains('ipg-success') || (url.contains('status=success') && !url.contains('status=failed'))) {
      final uri = Uri.parse(url);
      final invoice = uri.queryParameters['invoice'] ?? uri.queryParameters['oid'] ?? defaultInvoice;
      final amount = uri.queryParameters['amount'] ?? uri.queryParameters['chargetotal'] ?? '0.00';
      final txid = uri.queryParameters['txid'] ?? uri.queryParameters['approval_code'] ?? 'N/A';
      final type = uri.queryParameters['type'] ?? 'billing';
      callback('success', invoice, amount, txid, '', type);
    } else if (url.contains('PaymentFailedForCustomer') || url.contains('ipg-failure') || url.contains('status=failed')) {
      final uri = Uri.parse(url);
      final invoice = uri.queryParameters['invoice'] ?? uri.queryParameters['oid'] ?? defaultInvoice;
      final reason = uri.queryParameters['reason'] ?? uri.queryParameters['fail_reason'] ?? 'Payment failed or cancelled.';
      final type = uri.queryParameters['type'] ?? 'billing';
      callback('failed', invoice, '', '', reason, type);
    }
  }

  void _showSuccessDialog({
    required String invoice,
    required String amount,
    required String txid,
    required String type,
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        contentPadding: const EdgeInsets.all(24),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: Color(0xFFDCFCE7),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_circle_rounded,
                size: 52,
                color: Color(0xFF16A34A),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Payment Successful',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color(0xFF2A3A4A),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Invoice:', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                      Flexible(
                        child: Text(
                          invoice,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF15803D)),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  if (amount.isNotEmpty && amount != '0.00') ...[
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Amount:', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                        Text(
                          'AED ${double.tryParse(amount)?.toStringAsFixed(2) ?? amount}',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF15803D)),
                        ),
                      ],
                    ),
                  ],
                  if (txid.isNotEmpty && txid != 'N/A') ...[
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Transaction ID:', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                        Text(
                          txid,
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              type == 'billing'
                  ? 'Your bill payment has been processed successfully.'
                  : 'Your deposit payment has been processed successfully.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Color(0xFF166534), fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.pop(context);
                  _fetchPendingBills();
                  _fetchPreviousBills();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  elevation: 0,
                ),
                child: const Text('Done', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showFailureDialog({
    required String invoice,
    required String reason,
    required String type,
  }) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        contentPadding: const EdgeInsets.all(24),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: Color(0xFFFEE2E2),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.cancel_rounded,
                size: 52,
                color: Color(0xFFDC2626),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Payment Failed',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color(0xFFDC2626),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Invoice:', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                      Flexible(
                        child: Text(
                          invoice,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF2A3A4A)),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Reason:', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          reason.isNotEmpty ? reason : 'Unknown error',
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              type == 'billing'
                  ? 'Your bill payment could not be processed.'
                  : 'Your deposit payment could not be processed.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: const Text('Close', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF475569))),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.pop(context);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      elevation: 0,
                    ),
                    child: const Text('Try Again', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _handlePaymentSuccess(PaymentSuccessResponse response) {}
  void _handlePaymentError(PaymentFailureResponse response) {}
  void _handleExternalWallet(ExternalWalletResponse response) {}

  String _formatDate(String? raw) {
    if (raw == null || raw.isEmpty) return '-';
    try {
      final dt = DateTime.parse(raw).toLocal();
      return DateFormat('dd MMM yyyy').format(dt);
    } catch (_) {
      return raw;
    }
  }

  // ---------------- UI BUILD ----------------
  @override
  Widget build(BuildContext context) {
    const primaryBlue = Color(0xFF3F6289);

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
          onPressed: () => Navigator.pushReplacementNamed(context, '/dashboard'),
        ),
        title: const Text(
          'Bills & Payments',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        backgroundColor: primaryBlue,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: () {
              setState(() {
                _isLoadingPending = true;
                _isLoadingPrevious = true;
              });
              _fetchPendingBills();
              _fetchPreviousBills();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // ---------------- TOP SEGMENTED TAB SWITCHER ----------------
          Container(
            color: primaryBlue,
            padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
            child: Container(
              height: 48,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.18),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(
                children: [
                  // Tab 0: Pending Bills
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _selectedTab = 0),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        decoration: BoxDecoration(
                          color: _selectedTab == 0 ? Colors.white : Colors.transparent,
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: _selectedTab == 0
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.10),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  )
                                ]
                              : [],
                        ),
                        child: Center(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'Pending Bills',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: _selectedTab == 0 ? primaryBlue : Colors.white,
                                ),
                              ),
                              if (_pendingBills.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: _selectedTab == 0 ? const Color(0xFFDC2626) : Colors.white,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '${_pendingBills.length}',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: _selectedTab == 0 ? Colors.white : primaryBlue,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Tab 1: Previous Bills
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _selectedTab = 1),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        decoration: BoxDecoration(
                          color: _selectedTab == 1 ? Colors.white : Colors.transparent,
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: _selectedTab == 1
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.10),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  )
                                ]
                              : [],
                        ),
                        child: Center(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'Previous Bills',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: _selectedTab == 1 ? primaryBlue : Colors.white,
                                ),
                              ),
                              if (_previousBills.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: _selectedTab == 1 ? primaryBlue : Colors.white.withOpacity(0.8),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '${_previousBills.length}',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: _selectedTab == 1 ? Colors.white : primaryBlue,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ---------------- TAB CONTENT BODY ----------------
          Expanded(
            child: _selectedTab == 0 ? _buildPendingBillsTab() : _buildPreviousBillsTab(),
          ),
        ],
      ),
      bottomNavigationBar: const CustomBottomNavigationBar(currentIndex: 1),
    );
  }

  // ---------------- TAB 1: PENDING BILLS BUILDER (Payment.jsx) ----------------
  Widget _buildPendingBillsTab() {
    const primaryBlue = Color(0xFF3F6289);
    const textDark = Color(0xFF1E293B);
    const textLight = Color(0xFF64748B);

    if (_isLoadingPending) {
      return const Center(child: CircularProgressIndicator(color: primaryBlue));
    }

    return RefreshIndicator(
      onRefresh: _fetchPendingBills,
      color: primaryBlue,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Professional Total Pending Banner
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                  BoxShadow(
                    color: Colors.black.withOpacity(0.02),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
                border: Border.all(color: const Color(0xFFF1F5F9)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                            ),
                            child: const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF3F6289), size: 20),
                          ),
                          const SizedBox(width: 12),
                          const Text(
                            'Total Pending Due',
                            style: TextStyle(fontSize: 14, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                      if (_totalPendingAmount > 0)
                        ElevatedButton(
                          onPressed: () {
                            final billIds = _pendingBills.map((b) => b['billid']).where((id) => id != null).toList();
                            _startOnlinePayment(_totalPendingAmount, 'BULK', type: 'bulk_billing', ids: billIds);
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            minimumSize: const Size(0, 36),
                          ),
                          child: const Text('Pay All', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'AED ${_totalPendingAmount.toStringAsFixed(2)}',
                      style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Colors.black),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Modern Search Input
            Container(
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: TextField(
                controller: _pendingSearchController,
                onChanged: (_) => _applyPendingFilter(),
                style: const TextStyle(fontSize: 15, color: textDark),
                decoration: const InputDecoration(
                  hintText: 'Search pending bills...',
                  hintStyle: TextStyle(color: textLight, fontSize: 14),
                  prefixIcon: Icon(Icons.search_rounded, color: textLight, size: 22),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                ),
              ),
            ),

            const SizedBox(height: 24),
            
            const Text(
              'Pending Bills',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: textDark),
            ),
            const SizedBox(height: 12),

            if (_filteredPendingBills.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Column(
                  children: [
                    Icon(Icons.check_circle_rounded, size: 56, color: Color(0xFF10B981)),
                    SizedBox(height: 16),
                    Text(
                      'All Caught Up!',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: textDark),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'You have no pending bills at the moment.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: textLight),
                    ),
                  ],
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _filteredPendingBills.length,
                separatorBuilder: (_, __) => const SizedBox(height: 16),
                itemBuilder: (context, index) {
                  final item = _filteredPendingBills[index];
                  final month = _formatDate(item['billingmonth']);
                  final due = (item['total_due'] as double).toStringAsFixed(2);
                  final current = (item['current_amount'] as double).toStringAsFixed(2);
                  final prev = (item['previous_amount'] as double).toStringAsFixed(2);
                  final tower = item['towername'] as String;
                  final property = item['propertynumber'] as String;
                  final pdfUrl = item['pdfurl'] as String;
                  final billId = item['billid']?.toString() ?? '';

                  return Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0F172A).withOpacity(0.04),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                        BoxShadow(
                          color: const Color(0xFF0F172A).withOpacity(0.02),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                      border: Border.all(color: const Color(0xFFF1F5F9)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  '$tower ${property.isNotEmpty ? "• $property" : ""}',
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: textDark),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFF1F2),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  'Pending',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFE11D48)),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Billing Month: $month',
                            style: const TextStyle(fontSize: 13, color: textLight, fontWeight: FontWeight.w500),
                          ),
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: Divider(color: Color(0xFFF1F5F9), height: 1),
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('Current Bill', style: TextStyle(fontSize: 12, color: textLight)),
                                    const SizedBox(height: 4),
                                    Text('AED $current', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: textDark)),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    const Text('Arrears', style: TextStyle(fontSize: 12, color: textLight)),
                                    const SizedBox(height: 4),
                                    Text('AED $prev', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: textDark)),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    const Text('Total Due', style: TextStyle(fontSize: 12, color: textLight)),
                                    const SizedBox(height: 4),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerRight,
                                      child: Text('AED $due', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFFE11D48))),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              if (pdfUrl.isNotEmpty)
                                Expanded(
                                  flex: 1,
                                  child: OutlinedButton.icon(
                                    onPressed: () => _openPdf(pdfUrl),
                                    icon: const Icon(Icons.remove_red_eye_rounded, size: 18),
                                    label: const Text('PDF', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: textDark,
                                      side: const BorderSide(color: Color(0xFFE2E8F0)),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                      padding: const EdgeInsets.symmetric(vertical: 12),
                                      elevation: 0,
                                    ),
                                  ),
                                ),
                              if (pdfUrl.isNotEmpty) const SizedBox(width: 12),
                              Expanded(
                                flex: 2,
                                child: ElevatedButton.icon(
                                  onPressed: () => _startOnlinePayment(item['total_due'] as double, billId),
                                  icon: const Icon(Icons.payment_rounded, size: 18),
                                  label: const Text('Pay Now', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: primaryBlue,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                    elevation: 0,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),

            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  // ---------------- TAB 2: PREVIOUS BILLS BUILDER (OldBills.jsx) ----------------
  Widget _buildPreviousBillsTab() {
    const primaryBlue = Color(0xFF3F6289);

    if (_isLoadingPrevious) {
      return const Center(child: CircularProgressIndicator(color: primaryBlue));
    }

    return RefreshIndicator(
      onRefresh: _fetchPreviousBills,
      color: primaryBlue,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Search Bar
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: TextField(
                controller: _previousSearchController,
                onChanged: (_) => _applyPreviousFilter(),
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Search previous bills...',
                  hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 14),
                  prefixIcon: const Icon(Icons.search_rounded, color: primaryBlue),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                ),
              ),
            ),

            const SizedBox(height: 16),

            if (_filteredPreviousBills.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(30),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Column(
                  children: [
                    Icon(Icons.history_outlined, size: 48, color: Color(0xFF94A3B8)),
                    SizedBox(height: 12),
                    Text(
                      'No Previous Bills Found',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF2A3A4A)),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Try changing filter options or dates.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _filteredPreviousBills.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final item = _filteredPreviousBills[index];
                  final rawPaid = item['paiddate']?.toString() ?? '';
                  final rawMonth = item['billingmonth']?.toString() ?? '';
                  final displayDate = _formatDate(rawPaid.isNotEmpty && rawPaid.toLowerCase() != 'null' ? rawPaid : rawMonth);
                  final paidDate = _formatDate(rawPaid);
                  final amount = (item['totalamount'] as double).toStringAsFixed(2);
                  final tower = item['towername'] as String;
                  final property = item['propertynumber'] as String;
                  final pdfUrl = item['pdfurl'] as String;

                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.03),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayDate,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: primaryBlue),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '$tower ${property.isNotEmpty ? "• $property" : ""}',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF2A3A4A)),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Divider(color: Color(0xFFF1F5F9), height: 1),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Total Amount', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                                const SizedBox(height: 2),
                                Text('AED $amount', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: primaryBlue)),
                              ],
                            ),
                            if (paidDate != '-')
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  const Text('Paid Date', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                                  const SizedBox(height: 2),
                                  Text(paidDate, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF16A34A))),
                                ],
                              ),
                          ],
                        ),
                        if (pdfUrl.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: () => _openPdf(pdfUrl),
                              icon: const Icon(Icons.picture_as_pdf, size: 16, color: primaryBlue),
                              label: const Text('View Bill PDF', style: TextStyle(fontSize: 12)),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: primaryBlue,
                                side: const BorderSide(color: Color(0xFF93C5FD)),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),

            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}
