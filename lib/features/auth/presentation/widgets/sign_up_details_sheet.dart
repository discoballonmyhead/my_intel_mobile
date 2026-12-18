import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../core/constants/countries.dart';
import '../../../../core/constants/user_role.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/usecases/sign_up.dart';
import '../providers/auth_cubit.dart';
import 'auth_scaffold.dart';
import 'auth_widgets.dart';

/// Step 2 of Create account, shown as a sheet that rises over step 1:
/// "About you" for an Individual, "About your organization" for an
/// Organization. Step 1 (role, username, email, password) is passed in; the
/// account is created from here. [show] returns true once it's created.
class SignUpDetailsSheet extends StatefulWidget {
  const SignUpDetailsSheet({
    required this.email,
    required this.password,
    required this.username,
    required this.role,
    super.key,
  });

  final String email;
  final String password;
  final String username;
  final UserRole role;

  static Future<bool?> show(
    BuildContext context, {
    required String email,
    required String password,
    required String username,
    required UserRole role,
  }) =>
      showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        backgroundColor: context.palette.surface2,
        barrierColor: Colors.black.withValues(alpha: 0.35),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        builder: (_) => SignUpDetailsSheet(
          email: email,
          password: password,
          username: username,
          role: role,
        ),
      );

  static const List<String> orgTypes = [
    'News outlet',
    'NGO',
    'Research',
    'Government',
    'Other',
  ];

  @override
  State<SignUpDetailsSheet> createState() => _SignUpDetailsSheetState();
}

class _SignUpDetailsSheetState extends State<SignUpDetailsSheet> {
  final _formKey = GlobalKey<FormState>();
  final _fullName = TextEditingController();
  final _phone = TextEditingController();
  final _orgName = TextEditingController();
  final _website = TextEditingController();
  final _contactName = TextEditingController();
  final _contactRole = TextEditingController();

  Country? _country;
  late Country _dial = _deviceCountry() ?? Country.byCode('IN')!;
  DateTime? _birthDate;
  String? _orgType;

  bool get _isOrg => widget.role == UserRole.reporter;

  static Country? _deviceCountry() => Country.byCode(
      WidgetsBinding.instance.platformDispatcher.locale.countryCode);

  @override
  void dispose() {
    for (final c in [
      _fullName,
      _phone,
      _orgName,
      _website,
      _contactName,
      _contactRole,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, String> _details() {
    final digits = _phone.text.replaceAll(RegExp(r'\D'), '');
    final phone = '+${_dial.dial}$digits';
    if (_isOrg) {
      return {
        SignUpDetails.orgName: _orgName.text,
        SignUpDetails.orgType: _orgType ?? '',
        SignUpDetails.website: _website.text,
        SignUpDetails.country: _country?.code ?? '',
        SignUpDetails.contactName: _contactName.text,
        SignUpDetails.contactRole: _contactRole.text,
        SignUpDetails.phone: phone,
      };
    }
    return {
      SignUpDetails.fullName: _fullName.text,
      SignUpDetails.phone: phone,
      SignUpDetails.country: _country?.code ?? '',
      SignUpDetails.birthDate:
          _birthDate == null ? '' : DateFormat('yyyy-MM-dd').format(_birthDate!),
    };
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final auth = context.read<AuthCubit>();
    final ok = await auth.signUp(
      email: widget.email,
      password: widget.password,
      username: widget.username,
      role: widget.role,
      details: _details(),
    );
    if (ok && mounted) Navigator.of(context).pop(true);
  }

  Future<void> _pickCountry() async {
    final picked = await _CountrySheet.show(context, title: 'Country / region');
    if (picked != null) setState(() => _country = picked);
  }

  Future<void> _pickDial() async {
    final picked =
        await _CountrySheet.show(context, title: 'Country code', showDial: true);
    if (picked != null) setState(() => _dial = picked);
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(now.year - 25, now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'Date of birth',
    );
    if (picked != null) setState(() => _birthDate = picked);
  }

  String? _required(String? v, String message) =>
      (v ?? '').trim().isEmpty ? message : null;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return BlocBuilder<AuthCubit, AuthState>(
      builder: (context, state) {
        return Padding(
          // Lift the form above the keyboard.
          padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: AutofillGroup(
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _isOrg ? 'About your organization' : 'About you',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _isOrg
                          ? 'Our team uses this to verify your organization.'
                          : 'Only your name is shown on your profile.',
                      style: TextStyle(
                          fontSize: 14, color: palette.muted, height: 1.4),
                    ),
                    const SizedBox(height: 18),
                    if (state.failure != null)
                      AuthErrorBanner(message: state.failure!.message),
                    if (_isOrg) ..._orgFields() else ..._individualFields(),
                    const SizedBox(height: 18),
                    AuthPrimaryButton(
                      label: _isOrg
                          ? 'Request organization access'
                          : 'Join as individual',
                      loading: state.isLoading,
                      onPressed: _submit,
                    ),
                    if (_isOrg)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          'You can use Mint as an individual while we review it.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: palette.muted),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _individualFields() => [
        AuthField(
          controller: _fullName,
          hint: 'Full name',
          icon: Icons.badge_outlined,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.name],
          validator: (v) => _required(v, 'Enter your full name'),
        ),
        const SizedBox(height: 10),
        _phoneRow(),
        const SizedBox(height: 10),
        _countryField(),
        const SizedBox(height: 10),
        FormField<DateTime>(
          validator: (_) =>
              _birthDate == null ? 'Choose your date of birth' : null,
          builder: (field) => _PickerField(
            icon: Icons.cake_outlined,
            hint: 'Date of birth',
            text: _birthDate == null
                ? null
                : DateFormat('d MMM yyyy').format(_birthDate!),
            errorText: field.errorText,
            showChevron: false,
            onTap: () async {
              await _pickBirthDate();
              field.didChange(_birthDate);
            },
          ),
        ),
      ];

  List<Widget> _orgFields() => [
        AuthField(
          controller: _orgName,
          hint: 'Organization name',
          icon: Icons.apartment_outlined,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.organizationName],
          validator: (v) => _required(v, 'Enter the organization’s name'),
        ),
        const SizedBox(height: 10),
        _OrgTypeField(
          value: _orgType,
          onChanged: (v) => setState(() => _orgType = v),
        ),
        const SizedBox(height: 10),
        AuthField(
          controller: _website,
          hint: 'Website',
          icon: Icons.language_outlined,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.url],
          validator: (v) {
            final value = (v ?? '').trim();
            return value.contains('.') && !value.contains(' ')
                ? null
                : 'Enter the website, e.g. example.org';
          },
        ),
        const SizedBox(height: 10),
        _countryField(),
        const SizedBox(height: 10),
        AuthField(
          controller: _contactName,
          hint: 'Your name',
          icon: Icons.person_outline_rounded,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.name],
          validator: (v) => _required(v, 'Enter your name'),
        ),
        const SizedBox(height: 10),
        AuthField(
          controller: _contactRole,
          hint: 'Your role (e.g. Editor)',
          icon: Icons.work_outline_rounded,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.jobTitle],
          validator: (v) => _required(v, 'Enter your role'),
        ),
        const SizedBox(height: 10),
        _phoneRow(),
      ];

  /// Country code + phone number. Individuals give their own number;
  /// organizations the contact person's.
  Widget _phoneRow() => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: _PickerField(
              text: '${_dial.flag} +${_dial.dial}',
              onTap: _pickDial,
              semanticsLabel: 'Country code, ${_dial.name} +${_dial.dial}',
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: AuthField(
              controller: _phone,
              hint: 'Phone number',
              icon: Icons.call_outlined,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.telephoneNumberNational],
              validator: (v) {
                final digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
                return digits.length >= 6 && digits.length <= 15
                    ? null
                    : 'Enter a valid phone number';
              },
            ),
          ),
        ],
      );

  Widget _countryField() => FormField<Country>(
        validator: (_) => _country == null ? 'Choose a country' : null,
        builder: (field) => _PickerField(
          icon: Icons.public_outlined,
          hint: 'Country / region',
          text:
              _country == null ? null : '${_country!.flag}  ${_country!.name}',
          errorText: field.errorText,
          onTap: () async {
            await _pickCountry();
            field.didChange(_country);
          },
        ),
      );
}

/// Looks like [AuthField] but opens a picker instead of the keyboard.
class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.onTap,
    this.icon,
    this.hint,
    this.text,
    this.errorText,
    this.showChevron = true,
    this.semanticsLabel,
  });

  final VoidCallback onTap;
  final IconData? icon;
  final String? hint;
  final String? text;
  final String? errorText;
  final bool showChevron;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c, width: w),
        );
    final empty = text == null;
    return Semantics(
      button: true,
      label: semanticsLabel ?? (empty ? hint : '$hint, $text'),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          FocusScope.of(context).unfocus();
          onTap();
        },
        child: InputDecorator(
          isEmpty: empty,
          decoration: InputDecoration(
            hintText: hint,
            errorText: errorText,
            filled: true,
            fillColor: Theme.of(context).colorScheme.surface,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            prefixIcon: icon == null
                ? null
                : Icon(icon, size: 18, color: palette.muted),
            suffixIcon: showChevron
                ? Icon(Icons.expand_more_rounded,
                    size: 20, color: palette.muted)
                : null,
            border: border(palette.border),
            enabledBorder: border(palette.border),
            errorBorder: border(palette.accent2),
          ),
          child: Text(text ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15)),
        ),
      ),
    );
  }
}

/// Organization type drop-down, styled like the other fields.
class _OrgTypeField extends StatelessWidget {
  const _OrgTypeField({required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c, width: w),
        );
    return DropdownButtonFormField<String>(
      initialValue: value,
      onChanged: onChanged,
      validator: (v) => v == null ? 'Choose a type' : null,
      icon: Icon(Icons.expand_more_rounded, size: 20, color: palette.muted),
      borderRadius: BorderRadius.circular(14),
      dropdownColor: Theme.of(context).colorScheme.surface,
      style: TextStyle(
          fontSize: 15, color: Theme.of(context).colorScheme.onSurface),
      hint: Text('Organization type',
          style: TextStyle(fontSize: 15, color: palette.muted)),
      items: [
        for (final t in SignUpDetailsSheet.orgTypes)
          DropdownMenuItem(value: t, child: Text(t)),
      ],
      decoration: InputDecoration(
        filled: true,
        fillColor: Theme.of(context).colorScheme.surface,
        contentPadding: const EdgeInsets.fromLTRB(0, 15, 14, 15),
        prefixIcon:
            Icon(Icons.category_outlined, size: 18, color: palette.muted),
        border: border(palette.border),
        enabledBorder: border(palette.border),
        focusedBorder: border(palette.accent, 1.5),
        errorBorder: border(palette.accent2),
        focusedErrorBorder: border(palette.accent2, 1.5),
      ),
    );
  }
}

/// Searchable list of countries in a bottom sheet.
class _CountrySheet extends StatefulWidget {
  const _CountrySheet({required this.title, required this.showDial});

  final String title;
  final bool showDial;

  static Future<Country?> show(BuildContext context,
          {required String title, bool showDial = false}) =>
      showModalBottomSheet<Country>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _CountrySheet(title: title, showDial: showDial),
      );

  @override
  State<_CountrySheet> createState() => _CountrySheetState();
}

class _CountrySheetState extends State<_CountrySheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final q = _query.trim().toLowerCase();
    final list = q.isEmpty
        ? Country.all
        : Country.all
            .where((c) =>
                c.name.toLowerCase().contains(q) ||
                c.code.toLowerCase() == q ||
                '+${c.dial}'.startsWith(q.startsWith('+') ? q : '+$q'))
            .toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Text(widget.title,
                style: Theme.of(context).textTheme.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              autofocus: false,
              onChanged: (v) => setState(() => _query = v),
              inputFormatters: [LengthLimitingTextInputFormatter(40)],
              decoration: InputDecoration(
                hintText: 'Search',
                prefixIcon:
                    Icon(Icons.search_rounded, size: 20, color: palette.muted),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              controller: scroll,
              itemCount: list.length,
              itemBuilder: (context, i) {
                final c = list[i];
                return ListTile(
                  leading: Text(c.flag, style: const TextStyle(fontSize: 22)),
                  title: Text(c.name),
                  trailing: widget.showDial
                      ? Text('+${c.dial}',
                          style: TextStyle(color: palette.muted))
                      : null,
                  onTap: () => Navigator.of(context).pop(c),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
