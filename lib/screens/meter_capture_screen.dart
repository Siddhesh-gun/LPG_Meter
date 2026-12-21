import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/custom_bottom_nav_bar.dart';

class MeterCaptureScreen extends StatefulWidget {
  const MeterCaptureScreen({super.key});

  @override
  State<MeterCaptureScreen> createState() => _MeterCaptureScreenState();
}

class _MeterCaptureScreenState extends State<MeterCaptureScreen> {
  File? _imageFile;
  int _currentIndex = 2;
  final ImagePicker _picker = ImagePicker();
  bool _isUploading = false;
  bool _isLoading = true;
  bool _isUploadDisabled = false;
  String _uploadStatusMsg = "";

  @override
  void initState() {
    super.initState();
    _checkUploadStatus();
  }

  Future<void> _checkUploadStatus() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('userId');
      if (userId == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      
      final response = await http.get(
        Uri.parse('https://lpg.freesia.ae/api/v1/android/check-pending-reading/$userId')
      ).timeout(const Duration(seconds: 15));
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true) {
          if (mounted) {
            setState(() {
              if (data['pending'] == true) {
                _isUploadDisabled = true;
                _uploadStatusMsg = "Your gas meter image has been uploaded for admin review";
              } else if (data['rejected'] == true) {
                _isUploadDisabled = false;
                _uploadStatusMsg = "Previous photo rejected. Reason: ${data['reason']}";
              }
            });
          }
        }
      }
    } catch (e) {
      debugPrint('Error checking upload status: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _captureImage() async {
    try {
      final XFile? image = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
      );
      if (image != null) {
        setState(() {
          _imageFile = File(image.path);
        });
        _showConfirmationDialog();
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error capturing image: $e')));
    }
  }

  Future<void> _showConfirmationDialog() async {
    if (_imageFile == null) return;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm Image'),
        content: Image.file(_imageFile!, fit: BoxFit.contain),
        actions: [
          TextButton(
            onPressed: () {
              setState(() => _imageFile = null);
              Navigator.pop(context);
            },
            child: const Text('Retake'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _uploadImage();
            },
            child: const Text('Confirm & Upload'),
          ),
        ],
      ),
    );
  }

  Future<void> _uploadImage() async {
    if (_imageFile == null) return;

    setState(() => _isUploading = true);

    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('userId');
      final token = prefs.getString('token');

      if (userId == null) {
        throw Exception('No user ID found. Please login again.');
      }

      final imageBytes = await _imageFile!.readAsBytes();
      final fileExtension = _imageFile!.path.split('.').last.toLowerCase();
      String mimeType = 'image/jpeg';
      if (fileExtension == 'png') {
        mimeType = 'image/png';
      }

      final authHeaders = {
        'Content-Type': 'application/json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

      bool uploadSuccess = false;
      String? savedImageUrl;

      // Step 1: Request pre-signed upload URL from backend
      try {
        final presignResp = await http.post(
          Uri.parse('https://lpg.freesia.ae/api/v1/android/generate-upload-url'),
          headers: authHeaders,
          body: json.encode({'fileType': mimeType}),
        ).timeout(const Duration(seconds: 15));

        if (presignResp.statusCode == 200) {
          final presignData = json.decode(presignResp.body);
          if (presignData['success'] == true && presignData['uploadUrl'] != null) {
            final uploadUrl = presignData['uploadUrl'].toString();
            final fileNameKey = presignData['fileName']?.toString() ?? '';

            // Step 2: Directly upload image binary bytes to S3
            final s3PutResp = await http.put(
              Uri.parse(uploadUrl),
              headers: {'Content-Type': mimeType},
              body: imageBytes,
            ).timeout(const Duration(seconds: 60));

            if (s3PutResp.statusCode == 200 || s3PutResp.statusCode == 204) {
              savedImageUrl = fileNameKey;
              uploadSuccess = true;
            }
          }
        }
      } catch (s3Error) {
        debugPrint('Presigned S3 upload skipped/failed: $s3Error');
      }

      // Step 3: Call save-meter-reading endpoint
      http.Response response;
      if (uploadSuccess && savedImageUrl != null) {
        // Save via pre-signed S3 imageUrl
        response = await http.post(
          Uri.parse('https://lpg.freesia.ae/api/v1/android/save-meter-reading'),
          headers: authHeaders,
          body: json.encode({
            'userId': userId,
            'imageUrl': savedImageUrl,
          }),
        ).timeout(const Duration(seconds: 30));
      } else {
        // Fallback: direct multipart upload to backend
        var request = http.MultipartRequest(
          'POST',
          Uri.parse('https://lpg.freesia.ae/api/v1/android/save-meter-reading'),
        );
        if (token != null && token.isNotEmpty) {
          request.headers['Authorization'] = 'Bearer $token';
        }
        request.fields['userId'] = userId;
        request.files.add(
          http.MultipartFile.fromBytes(
            'file',
            imageBytes,
            filename: 'meter_${DateTime.now().millisecondsSinceEpoch}.$fileExtension',
          ),
        );
        final streamedResponse = await request.send().timeout(const Duration(seconds: 60));
        response = await http.Response.fromStream(streamedResponse);
      }

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Meter reading uploaded successfully'),
              backgroundColor: Colors.green,
            ),
          );
          setState(() => _imageFile = null);
          Navigator.pushReplacementNamed(context, '/dashboard');
        } else {
          throw Exception(data['error'] ?? 'Upload failed');
        }
      } else {
        throw Exception('Server response ${response.statusCode}: ${response.body}');
      }
    } catch (e) {
      print("Upload error: $e");
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to upload reading: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      setState(() => _isUploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const primaryBlue = Color(0xFF3F6289);
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: Colors.white,
            size: 20,
          ),
          onPressed: () =>
              Navigator.pushReplacementNamed(context, '/dashboard'),
        ),
        title: const Text(
          'Capture Meter Reading',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: primaryBlue,
        elevation: 0,
      ),
      body: Center(
        child: _isLoading
            ? const CircularProgressIndicator(color: primaryBlue)
            : _isUploading
                ? Container(
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.05),
                          blurRadius: 20,
                        ),
                      ],
                    ),
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          height: 50,
                          width: 50,
                          child: CircularProgressIndicator(
                            color: primaryBlue,
                            strokeWidth: 4,
                          ),
                        ),
                        SizedBox(height: 24),
                        Text(
                          'Uploading Reading...',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF2A3A4A),
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Please do not close the app.',
                          style: TextStyle(color: Colors.black54),
                        ),
                      ],
                    ),
                  )
                : _isUploadDisabled
                    ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24.0),
                        child: Container(
                          padding: const EdgeInsets.all(32),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: const Color(0xFFFEF08A)),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.05),
                                blurRadius: 20,
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: const BoxDecoration(
                                  color: Color(0xFFFEF9C3),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.pending_actions_rounded,
                                  size: 40,
                                  color: Color(0xFFCA8A04),
                                ),
                              ),
                              const SizedBox(height: 24),
                              const Text(
                                'Pending for Admin Review',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF854D0E),
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _uploadStatusMsg.isNotEmpty 
                                    ? _uploadStatusMsg 
                                    : "Your gas meter image has been uploaded for admin review",
                                style: const TextStyle(
                                  fontSize: 15,
                                  color: Color(0xFFA16207),
                                  fontWeight: FontWeight.w500,
                                  height: 1.5,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24.0),
                        child: Container(
                          padding: const EdgeInsets.all(40),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(32),
                            boxShadow: [
                              BoxShadow(
                                color: primaryBlue.withOpacity(0.08),
                                blurRadius: 24,
                                offset: const Offset(0, 12),
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_uploadStatusMsg.isNotEmpty) ...[
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  margin: const EdgeInsets.only(bottom: 24),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF2F2),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: const Color(0xFFFECACA)),
                                  ),
                                  child: Text(
                                    _uploadStatusMsg,
                                    style: const TextStyle(
                                      color: Color(0xFF991B1B),
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                              Container(
                                padding: const EdgeInsets.all(24),
                                decoration: const BoxDecoration(
                                  color: Color(0xFFF5F7FA),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.camera_alt_rounded,
                                  size: 80,
                                  color: primaryBlue,
                                ),
                              ),
                              const SizedBox(height: 32),
                              const Text(
                                'Ready to Capture?',
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF2A3A4A),
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'Take a clear photo of your LPG meter reading ensuring all digits are visible.',
                                style: TextStyle(
                                  fontSize: 15,
                                  color: Colors.black54,
                                  height: 1.5,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 40),
                              SizedBox(
                                width: double.infinity,
                                height: 56,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: primaryBlue,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    elevation: 4,
                                    shadowColor: primaryBlue.withOpacity(0.4),
                                  ),
                                  icon: const Icon(
                                    Icons.camera_rounded,
                                    color: Colors.white,
                                    size: 24,
                                  ),
                                  label: const Text(
                                    'Open Camera',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  onPressed: _captureImage,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
      ),
      bottomNavigationBar: const CustomBottomNavigationBar(currentIndex: 2),
    );
  }
}
