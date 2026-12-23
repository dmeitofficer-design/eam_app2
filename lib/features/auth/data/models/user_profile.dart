import 'package:equatable/equatable.dart';

/// Ordered lowest → highest access in the client manager. Store keeper,
/// accountant and manager are viewers there; their Delivery Challan portal
/// rights come from the portal getters below, never from this order.
enum AppRole {
  viewer('user', 'Viewer'),
  storeKeeper('store_keeper', 'Store Keeper'),
  accountant('accountant', 'Accountant'),
  manager('manager', 'Manager'),
  dataEntry('data_entry', 'Data Entry'),
  admin('admin', 'Admin'),
  superAdmin('super_admin', 'Super Admin');

  const AppRole(this.value, this.label);

  /// Value stored in the database `app_role` enum.
  final String value;
  final String label;

  static AppRole fromString(String? value) {
    switch (value?.toLowerCase()) {
      case 'super_admin':
      case 'superadmin':
        return AppRole.superAdmin;
      case 'admin':
        return AppRole.admin;
      case 'data_entry':
        return AppRole.dataEntry;
      case 'accountant':
        return AppRole.accountant;
      case 'manager':
        return AppRole.manager;
      case 'store_keeper':
        return AppRole.storeKeeper;
      default:
        return AppRole.viewer;
    }
  }

  bool operator >=(AppRole other) => index >= other.index;
}

class UserProfile extends Equatable {
  final String id;
  final String? fullName;
  final String? email;
  final AppRole role;
  final bool isBanned;
  final DateTime createdAt;

  const UserProfile({
    required this.id,
    this.fullName,
    this.email,
    required this.role,
    this.isBanned = false,
    required this.createdAt,
  });

  /// Admin or super admin: management pages, approvals, full machine details.
  bool get isAdmin => role >= AppRole.admin;

  /// True ONLY for superAdmin (used to gate delete actions)
  bool get isSuperAdmin => role == AppRole.superAdmin;
  bool get canDelete => role == AppRole.superAdmin;

  /// May add clients and machines (data entry's need approval).
  bool get canSubmit => role >= AppRole.dataEntry;

  /// May add clients: also managers, who can't add machines (migration 034).
  bool get canAddClients => canSubmit || role == AppRole.manager;

  /// Submissions from this user wait for an admin's approval.
  bool get needsApproval => role == AppRole.dataEntry || role == AppRole.manager;

  /// Engineers tab: data entry and above (not viewers or accountants).
  bool get canSeeEngineers => role >= AppRole.dataEntry;

  /// May see, add and edit purchase bills.
  bool get canManagePurchases => isAdmin || role == AppRole.accountant || role == AppRole.manager;

  // ── Delivery Challan portal (separate from the roles above) ──

  /// Sees the portal. Operators and viewers never do.
  bool get canUsePortal => isAdmin || const {AppRole.storeKeeper, AppRole.accountant, AppRole.manager}.contains(role);

  /// Changes apply at once; approves others' changes and delete requests.
  bool get canApproveChallans => isAdmin || role == AppRole.manager;

  /// Records payments against bills (migration 029).
  bool get canRecordPayments => canApproveChallans || role == AppRole.accountant;

  /// Creates and edits challans, but they wait for a manager / admin.
  bool get challanNeedsApproval => canUsePortal && !canApproveChallans;

  /// Trash page: super admins see everything, managers / admins only challans.
  bool get canSeeTrash => isSuperAdmin || canApproveChallans;

  /// Technical machine config (PC, network, licenses, invoice) is admin-only.
  bool get canSeeMachineDetails => isAdmin;

  bool get hasName => fullName != null && fullName!.trim().isNotEmpty;

  /// Name for display, falling back to the email.
  String get displayName => hasName ? fullName!.trim() : (email ?? 'User');

  /// Roles this user may assign when creating or editing other users.
  List<AppRole> get assignableRoles => switch (role) {
        AppRole.superAdmin => const [
            AppRole.viewer, AppRole.storeKeeper, AppRole.accountant, AppRole.manager, AppRole.dataEntry, AppRole.admin,
          ],
        AppRole.admin => const [AppRole.viewer, AppRole.storeKeeper, AppRole.accountant, AppRole.manager, AppRole.dataEntry],
        _ => const [],
      };

  /// Whether this user may edit [other] (name/role) from User Management.
  bool canManage(UserProfile other) =>
      other.id != id && (isSuperAdmin || (isAdmin && role.index > other.role.index));

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['id'] as String,
      fullName: json['full_name'] as String?,
      email: json['email'] as String?,
      role: AppRole.fromString(json['role'] as String?),
      isBanned: json['is_banned'] as bool? ?? false,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  UserProfile copyWith({String? fullName, AppRole? role, bool? isBanned}) =>
      UserProfile(
        id: id,
        fullName: fullName ?? this.fullName,
        email: email,
        role: role ?? this.role,
        isBanned: isBanned ?? this.isBanned,
        createdAt: createdAt,
      );

  @override
  List<Object?> get props => [id, fullName, email, role, isBanned];
}

/// First word of a person's name, for compact "updated by" labels.
String firstNameOf(String? name) {
  final trimmed = name?.trim() ?? '';
  if (trimmed.isEmpty) return '';
  final first = trimmed.split(RegExp(r'\s+')).first;
  // Emails stored as a fallback name: show the part before '@'.
  return first.split('@').first;
}
