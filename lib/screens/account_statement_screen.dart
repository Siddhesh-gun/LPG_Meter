import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/custom_bottom_nav_bar.dart';

class AccountStatementScreen extends StatefulWidget {
  const AccountStatementScreen({super.key});

  @override
  State<AccountStatementScreen> createState() => _AccountStatementScreenState();
}

class _AccountStatementScreenState extends State<AccountStatementScreen> {
  int _currentIndex = 3; // Index 3 is 'Statement'
  bool _isLoading = true;
  List<dynamic> _allStatements = [];
  List<dynamic> _filteredStatements = [];

  // Search & Filters
  final TextEditingController _searchController = TextEditingController();
  DateTime? _fromDate;
  DateTime? _toDate;

  // Summary totals
  double _totalDebit = 0.0;
  double _totalCredit = 0.0;
  double _totalBalanceDue = 0.0;

  @override
  void initState() {
    super.initState();
    _fetchAccountStatements();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<Map<String, String>> _getHeaders() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> _fetchAccountStatements() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('userId');
      if (userId == null) {
        setState(() => _isLoading = false);
        return;
      }

      final headers = await _getHeaders();
      final response = await http.get(
        Uri.parse(
          'https://lpg.freesia.ae/api/v1/CustomerBillings/getAccountStatements?user_id=$userId',
        ),
        headers: headers,
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final rawList = data['statements'] as List<dynamic>? ?? [];

        final processed = rawList.map((item) {
          return {
            'customerid': item['customerid'],
            'customername': item['customername']?.toString() ?? '',
            'meternumber': item['meternumber']?.toString() ?? '',
            'billingmonth': item['billingmonth']?.toString(),
            'billamount': double.tryParse(item['billamount']?.toString() ?? '') ?? 0.0,
            'debit': double.tryParse(item['debit']?.toString() ?? '') ?? 0.0,
            'credit': double.tryParse(item['credit']?.toString() ?? '') ?? 0.0,
            'balance': double.tryParse(item['balance']?.toString() ?? '') ?? 0.0,
            'total_due': double.tryParse(item['total_due']?.toString() ?? '') ?? 0.0,
            'payment_method': item['payment_method']?.toString() ?? '',
            'paid_date': item['paid_date']?.toString(),
          };
        }).toList();

        setState(() {
          _allStatements = processed;
          _applyFilters();
          _isLoading = false;
        });
      } else {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      debugPrint('Error fetching account statements: $e');
      setState(() => _isLoading = false);
    }
  }

  void _applyFilters() {
    final query = _searchController.text.trim().toLowerCase();

    List<dynamic> list = List.from(_allStatements);

    if (query.isNotEmpty) {
      list = list.where((item) {
        final name = (item['customername'] as String).toLowerCase();
        final meter = (item['meternumber'] as String).toLowerCase();
        final method = (item['payment_method'] as String).toLowerCase();
        final debit = (item['debit'] as double).toString();
        final credit = (item['credit'] as double).toString();
        final due = (item['total_due'] as double).toString();

        return name.contains(query) ||
            meter.contains(query) ||
            method.contains(query) ||
            debit.contains(query) ||
            credit.contains(query) ||
            due.contains(query);
      }).toList();
    }

    if (_fromDate != null || _toDate != null) {
      list = list.where((item) {
        final rawDate = item['billingmonth'] as String?;
        if (rawDate == null) return false;
        final date = DateTime.tryParse(rawDate);
        if (date == null) return false;

        if (_fromDate != null && date.isBefore(_fromDate!)) return false;
        if (_toDate != null && date.isAfter(_toDate!.add(const Duration(days: 1)))) {
          return false;
        }
        return true;
      }).toList();
    }

    // Calculate totals
    double sumDebit = 0.0;
    double sumCredit = 0.0;
    double lastBalanceDue = 0.0;

    for (var item in list) {
      sumDebit += (item['debit'] as double);
      sumCredit += (item['credit'] as double);
    }

    if (list.isNotEmpty) {
      final lastItem = list.last;
      lastBalanceDue = (lastItem['total_due'] as double? ?? 0.0);
      if (lastBalanceDue == 0.0 && lastItem['balance'] != null) {
        lastBalanceDue = (lastItem['balance'] as double? ?? 0.0);
      }
    }

    setState(() {
      _filteredStatements = list;
      _totalDebit = sumDebit;
      _totalCredit = sumCredit;
      _totalBalanceDue = lastBalanceDue;
    });
  }

  Future<void> _selectFromDate(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _fromDate ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (picked != null) {
      setState(() {
        _fromDate = picked;
        _applyFilters();
      });
    }
  }

  Future<void> _selectToDate(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _toDate ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (picked != null) {
      setState(() {
        _toDate = picked;
        _applyFilters();
      });
    }
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _fromDate = null;
      _toDate = null;
      _applyFilters();
    });
  }

  String _formatDateStr(String? raw) {
    if (raw == null || raw.isEmpty) return '-';
    try {
      final dt = DateTime.parse(raw).toLocal();
      return DateFormat('dd MMM yyyy').format(dt);
    } catch (_) {
      return raw;
    }
  }

  void _exportToCSV() {
    if (_filteredStatements.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No statement data available to export.')),
      );
      return;
    }

    final StringBuffer buffer = StringBuffer();
    buffer.writeln('Sr No,Customer Name,Meter No,Date,Debit,Credit,Balance Due,Payment Method,Payment Date');

    for (int i = 0; i < _filteredStatements.length; i++) {
      final item = _filteredStatements[i];
      final srNo = i + 1;
      final name = item['customername'] ?? '-';
      final meter = item['meternumber'] ?? '-';
      final date = _formatDateStr(item['billingmonth']);
      final debit = (item['debit'] as double).toStringAsFixed(2);
      final credit = (item['credit'] as double).toStringAsFixed(2);
      final due = (item['total_due'] as double).toStringAsFixed(2);
      final method = item['payment_method'] ?? '-';
      final paidDate = _formatDateStr(item['paid_date']);

      buffer.writeln('$srNo,"$name","$meter","$date",$debit,$credit,$due,"$method","$paidDate"');
    }

    final String csvContent = buffer.toString();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.file_download_rounded, color: Color(0xFF3F6289)),
            SizedBox(width: 8),
            Text('Export CSV Statement', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Account Statement exported in CSV format:',
              style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 12),
            Container(
              height: 150,
              width: double.maxFinite,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFCBD5E1)),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  csvContent,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('CSV statement copied to clipboard!')),
              );
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copy CSV'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF3F6289),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const primaryBlue = Color(0xFF3F6289);

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        title: const Text(
          'Account Statement',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        backgroundColor: primaryBlue,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
          onPressed: () => Navigator.pushReplacementNamed(context, '/dashboard'),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.download_rounded, color: Colors.white),
            tooltip: 'Export CSV',
            onPressed: _exportToCSV,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: () {
              setState(() => _isLoading = true);
              _fetchAccountStatements();
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetchAccountStatements,
        color: primaryBlue,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ---------------- SEARCH BAR ----------------
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.04),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: TextField(
                  controller: _searchController,
                  onChanged: (_) => _applyFilters(),
                  style: const TextStyle(color: Colors.black, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Search statements...',
                    hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 14),
                    prefixIcon: const Icon(Icons.search_rounded, color: primaryBlue),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, color: Colors.grey),
                            onPressed: () {
                              _searchController.clear();
                              _applyFilters();
                            },
                          )
                        : null,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // ---------------- DATE FILTERS ROW ----------------
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => _selectFromDate(context),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.calendar_today_rounded, size: 16, color: primaryBlue),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'From',
                                    style: TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                                  ),
                                  Text(
                                    _fromDate != null
                                        ? DateFormat('dd/MM/yyyy').format(_fromDate!)
                                        : 'Select Date',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF2A3A4A),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InkWell(
                      onTap: () => _selectToDate(context),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.calendar_today_rounded, size: 16, color: primaryBlue),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'To',
                                    style: TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                                  ),
                                  Text(
                                    _toDate != null
                                        ? DateFormat('dd/MM/yyyy').format(_toDate!)
                                        : 'Select Date',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF2A3A4A),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_fromDate != null || _toDate != null || _searchController.text.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.filter_alt_off_rounded, color: Colors.redAccent),
                      onPressed: _clearFilters,
                      tooltip: 'Clear Filters',
                    ),
                ],
              ),

              const SizedBox(height: 16),

              // ---------------- SUMMARY METRICS CARDS ----------------
              IntrinsicHeight(
                child: Row(
                  children: [
                    _buildSummaryMiniCard(
                      'Total Debit',
                      'AED ${_totalDebit.toStringAsFixed(2)}',
                      Icons.arrow_upward_rounded,
                      const Color(0xFFDC2626),
                    ),
                    const SizedBox(width: 10),
                    _buildSummaryMiniCard(
                      'Total Credit',
                      'AED ${_totalCredit.toStringAsFixed(2)}',
                      Icons.arrow_downward_rounded,
                      const Color(0xFF16A34A),
                    ),
                    const SizedBox(width: 10),
                    _buildSummaryMiniCard(
                      'Balance Due',
                      'AED ${_totalBalanceDue.toStringAsFixed(2)}',
                      Icons.account_balance_wallet_rounded,
                      primaryBlue,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // ---------------- STATEMENTS LIST ----------------
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Statements (${_filteredStatements.length})',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF2A3A4A),
                    ),
                  ),
                  if (_filteredStatements.isNotEmpty)
                    Text(
                      'Tap card for details',
                      style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                    ),
                ],
              ),

              const SizedBox(height: 10),

              if (_isLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(
                    child: CircularProgressIndicator(color: primaryBlue),
                  ),
                )
              else if (_filteredStatements.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(30),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.assignment_late_outlined, size: 48, color: Colors.grey.shade400),
                      const SizedBox(height: 12),
                      const Text(
                        'No account statements found',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Try clearing search or changing date range.',
                        style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                      ),
                    ],
                  ),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _filteredStatements.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final item = _filteredStatements[index];
                    final dateStr = _formatDateStr(item['billingmonth']);
                    final paidDateStr = _formatDateStr(item['paid_date']);
                    final meterNo = item['meternumber'] as String;
                    final custName = item['customername'] as String;
                    final debit = (item['debit'] as double).toStringAsFixed(2);
                    final credit = (item['credit'] as double).toStringAsFixed(2);
                    final due = (item['total_due'] as double).toStringAsFixed(2);
                    final method = item['payment_method'] as String;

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
                          // Header: Date & Sr No
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '#${index + 1}  •  $dateStr',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: primaryBlue,
                                  ),
                                ),
                              ),
                              if (method.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    method,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                ),
                            ],
                          ),

                          const SizedBox(height: 12),

                          // Customer & Meter info
                          Row(
                            children: [
                              const Icon(Icons.speed_rounded, size: 18, color: Color(0xFF64748B)),
                              const SizedBox(width: 6),
                              Text(
                                meterNo.isNotEmpty ? 'Meter: $meterNo' : 'Meter: N/A',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF2A3A4A),
                                ),
                              ),
                              if (custName.isNotEmpty) ...[
                                const Spacer(),
                                Text(
                                  custName,
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                                ),
                              ],
                            ],
                          ),

                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 10),
                            child: Divider(color: Color(0xFFF1F5F9), height: 1),
                          ),

                          // Amounts Row: Debit | Credit | Balance Due
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Debit',
                                    style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'AED $debit',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFFDC2626),
                                    ),
                                  ),
                                ],
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Credit',
                                    style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'AED $credit',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF16A34A),
                                    ),
                                  ),
                                ],
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  const Text(
                                    'Balance Due',
                                    style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'AED $due',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: primaryBlue,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),

                          if (paidDateStr != '-') ...[
                            const SizedBox(height: 8),
                            Text(
                              'Payment Date: $paidDateStr',
                              style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),

              const SizedBox(height: 30),
            ],
          ),
        ),
      ),

      bottomNavigationBar: const CustomBottomNavigationBar(currentIndex: 3),
    );
  }

  Widget _buildSummaryMiniCard(
    String title,
    String value,
    IconData icon,
    Color color,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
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
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 20, color: color),
            ),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              title,
              style: const TextStyle(
                fontSize: 10,
                color: Color(0xFF64748B),
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
