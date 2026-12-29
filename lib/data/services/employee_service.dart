import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/postgrest_utils.dart';
import '../../core/utils/storage_files.dart';
import '../models/employee_model.dart';
import '../models/employee_salary_model.dart';
import '../models/job_title_model.dart';

class EmployeeService {
  final SupabaseClient _client = Supabase.instance.client;

  // ============================================
  // DEPARTMENTS
  // ============================================
  Future<List<Map<String, dynamic>>> getDepartments() async {
    final data = await _client
        .from(AppConstants.tableDepartments)
        .select('id, name')
        .eq('is_active', true)
        .order('name', ascending: true);
    return List<Map<String, dynamic>>.from(data as List);
  }

  // ============================================
  // JOB TITLES
  // ============================================
  Future<List<JobTitleModel>> getJobTitles() async {
    // بنجيب كل الأعمدة عشان name_en و name_zh ييجوا معانا
    final data = await _client
        .from(AppConstants.tableJobTitles)
        .select()
        .eq('is_active', true)
        .order('name', ascending: true);

    debugPrint('GET JOB TITLES: ${data.length} rows');
    return (data as List)
        .map((e) => JobTitleModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<JobTitleModel> createJobTitle(JobTitleModel title) async {
    await _client.from(AppConstants.tableJobTitles).insert(title.toJson());
    return title;
  }

  Future<void> updateJobTitle(String id, Map<String, dynamic> updates) async {
    await _client
        .from(AppConstants.tableJobTitles)
        .update(updates)
        .eq('id', id);
  }

  Future<void> deleteJobTitle(String id) async {
    await _client
        .from(AppConstants.tableJobTitles)
        .update({'is_active': false}).eq('id', id);
  }

  // ============================================
  // EMPLOYEES
  // ============================================
  Future<List<EmployeeModel>> getEmployees({
    String? departmentId,
    String? jobTitleId,
    String? status,
    String? search,
    required int from,
    required int to,
  }) async {
    try {
      var query = _client.from(AppConstants.tableEmployees).select();

      if (departmentId != null) query = query.eq('department_id', departmentId);
      if (jobTitleId != null) query = query.eq('job_title_id', jobTitleId);
      if (status != null) query = query.eq('status', status);
      if (search != null && search.trim().isNotEmpty) {
        query = query.or(
          containsAnyFilter(['full_name', 'employee_code', 'phone'], search),
        );
      }

      final data = await query
          .order('created_at', ascending: false)
          .order('id')
          .range(from, to);
      debugPrint('GET EMPLOYEES: ${data.length} rows');
      return (data as List)
          .map((e) => EmployeeModel.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('GET EMPLOYEES ERROR: $e');
      rethrow;
    }
  }

  Future<EmployeeModel?> getEmployeeById(String id) async {
    final data = await _client
        .from(AppConstants.tableEmployees)
        .select()
        .eq('id', id)
        .maybeSingle();
    if (data == null) return null;
    return EmployeeModel.fromJson(data);
  }

  Future<EmployeeModel> createEmployee(EmployeeModel employee) async {
    try {
      final payload = employee.toJson();

      final data = await _client
          .from(AppConstants.tableEmployees)
          .insert(payload)
          .select()
          .single();

      return EmployeeModel.fromJson(data);
    } catch (e) {
      debugPrint('CREATE EMPLOYEE ERROR: $e');
      rethrow;
    }
  }

  Future<EmployeeModel> updateEmployee(
    String id,
    Map<String, dynamic> updates,
  ) async {
    final data = await _client
        .from(AppConstants.tableEmployees)
        .update(updates)
        .eq('id', id)
        .select()
        .single();
    return EmployeeModel.fromJson(data);
  }

  Future<void> deleteEmployee(String id) async {
    await _client
        .from(AppConstants.tableEmployees)
        .update({'status': 'terminated'}).eq('id', id);
  }

  // ============================================
  // EMPLOYEE SALARIES
  // ============================================
  Future<List<EmployeeSalaryModel>> getEmployeeSalaries(
    String employeeId,
  ) async {
    final data = await _client
        .from(AppConstants.tableEmployeeSalaries)
        .select()
        .eq('employee_id', employeeId)
        .order('effective_from', ascending: false);
    return (data as List)
        .map((e) => EmployeeSalaryModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<EmployeeSalaryModel?> getCurrentSalary(String employeeId) async {
    final data = await _client
        .from(AppConstants.tableEmployeeSalaries)
        .select()
        .eq('employee_id', employeeId)
        .isFilter('effective_to', null)
        .maybeSingle();
    if (data == null) return null;
    return EmployeeSalaryModel.fromJson(data);
  }

  Future<EmployeeSalaryModel> createSalary(EmployeeSalaryModel salary) async {
    await _client
        .from(AppConstants.tableEmployeeSalaries)
        .insert(salary.toJson());
    return salary;
  }

  // ============================================
  // EMPLOYEE DOCUMENTS
  // ============================================
  Future<List<Map<String, dynamic>>> getEmployeeDocuments(
    String employeeId,
  ) async {
    final data = await _client
        .from(AppConstants.tableEmployeeDocuments)
        .select()
        .eq('employee_id', employeeId)
        .order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(data as List);
  }

  static const maxDocumentBytes = 20 * 1024 * 1024;

  /// Accepted file types, the same list as on the storage bucket.
  static const documentTypes = {
    'pdf': 'application/pdf',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'doc': 'application/msword',
    'docx':
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  };

  /// Stores the file in a private bucket. `file_url` holds its path there, and
  /// [getDocumentLink] makes a short-lived link to read it.
  Future<void> uploadDocument({
    required String employeeId,
    required Uint8List bytes,
    required String fileName,
    required String documentType,
    required String title,
    DateTime? expiryDate,
  }) async {
    final ext = extensionOf(fileName);
    final path = '$employeeId/${DateTime.now().microsecondsSinceEpoch}.$ext';
    final bucket = _client.storage.from(AppConstants.bucketEmployeeDocs);
    await bucket.uploadBinary(path, bytes,
        fileOptions: FileOptions(contentType: documentTypes[ext]));
    try {
      await _client.from(AppConstants.tableEmployeeDocuments).insert({
        'employee_id': employeeId,
        'document_type': documentType,
        'title': title,
        'file_url': path,
        'file_size': bytes.length,
        'expiry_date': expiryDate?.toIso8601String().split('T').first,
        'uploaded_by': _client.auth.currentUser?.id,
      });
    } catch (_) {
      // No row points at the file, so nobody could find it again.
      await bucket.remove([path]);
      rethrow;
    }
  }

  Future<String> getDocumentLink(String path) => _client.storage
      .from(AppConstants.bucketEmployeeDocs)
      .createSignedUrl(path, 300);

  Future<void> deleteDocument(String documentId, String path) async {
    await _client
        .from(AppConstants.tableEmployeeDocuments)
        .delete()
        .eq('id', documentId);
    await _client.storage.from(AppConstants.bucketEmployeeDocs).remove([path]);
  }
}
