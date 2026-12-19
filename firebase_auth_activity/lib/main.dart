import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'firebase_options.dart';

/// Guided Activity 3 - Firebase Authentication and Authorization.
///
/// Authentication identifies the signed-in account (Firebase Authentication).
/// Authorization decides what that account may do: the app reads the role
/// document for the signed-in UID and hides the management controls from
/// regular users, while the published Firestore rules enforce the same
/// permissions for every mobile and web request.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Flutter web normally enables its accessibility DOM only after a click.
  // Turning semantics on at startup keeps the app usable for screen readers
  // and for automated accessibility tools.
  if (kIsWeb) {
    SemanticsBinding.instance.ensureSemantics();
  }

  runApp(const InventoryApp());
}

// ---------------------------------------------------------------------------
// Item rules (also used by the automated tests)
// ---------------------------------------------------------------------------

/// Item names must contain 1-80 characters.
String? validateItemName(String value) {
  final String name = value.trim();
  if (name.isEmpty) {
    return 'Item name is required.';
  }
  if (name.length > 80) {
    return 'Item name must be 80 characters or fewer.';
  }
  return null;
}

/// Quantities must be whole numbers from 0 to 999999.
String? validateQuantity(String value) {
  final String raw = value.trim();
  if (raw.isEmpty) {
    return 'Quantity is required.';
  }
  final int? quantity = int.tryParse(raw);
  if (quantity == null) {
    return 'Quantity must be a whole number.';
  }
  if (quantity < 0 || quantity > 999999) {
    return 'Quantity must be between 0 and 999999.';
  }
  return null;
}

/// Turns the Firebase Authentication error codes into plain messages.
String describeAuthError(Object error) {
  if (error is FirebaseAuthException) {
    switch (error.code) {
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect password for that account.';
      case 'user-not-found':
        return 'No account found for that email.';
      case 'email-already-in-use':
        return 'That email is already registered.';
      case 'invalid-email':
        return 'Enter a valid email address.';
      case 'weak-password':
        return 'Password must be at least 6 characters.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';
      case 'user-disabled':
        return 'That account has been disabled.';
      default:
        return error.message ?? 'Authentication failed.';
    }
  }
  return 'Unexpected error: $error';
}

// ---------------------------------------------------------------------------
// App shell and access gates
// ---------------------------------------------------------------------------

class InventoryApp extends StatelessWidget {
  const InventoryApp({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0F766E),
      brightness: Brightness.light,
    );

    return MaterialApp(
      title: 'Simple Inventory',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFFF3F7F5),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFFF8FBF9),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(color: Color(0xFFD6E2DC)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(color: Color(0xFFD6E2DC)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(color: Color(0xFF0F766E), width: 1.6),
          ),
        ),
        snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
      ),
      home: const AuthGate(),
    );
  }
}

/// Chooses Login or the signed-in screens from authStateChanges().
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (BuildContext context, AsyncSnapshot<User?> snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final User? user = snapshot.data;
        if (user == null) {
          return const LoginScreen();
        }
        return RoleGate(user: user);
      },
    );
  }
}

/// Reads the users document for the signed-in UID to identify an admin;
/// every other value uses user access.
class RoleGate extends StatelessWidget {
  const RoleGate({super.key, required this.user});

  final User user;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: FirebaseFirestore.instance.doc('users/${user.uid}').get(),
      builder: (BuildContext context,
          AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  CircularProgressIndicator(),
                  SizedBox(height: 14),
                  Text('Checking access...'),
                ],
              ),
            ),
          );
        }
        String role = 'user';
        if (snapshot.hasData && snapshot.data!.exists) {
          final Object? value = snapshot.data!.data()?['role'];
          if (value is String) {
            role = value;
          }
        }
        return InventoryScreen(user: user, isAdmin: role == 'admin');
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Login / register
// ---------------------------------------------------------------------------

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirm = TextEditingController();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  bool _registerMode = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _switchMode({required bool register}) {
    setState(() {
      _registerMode = register;
      _error = null;
    });
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    final String email = _email.text.trim();
    final String password = _password.text;

    if (email.isEmpty) {
      setState(() => _error = 'Email is required.');
      return;
    }
    if (!email.contains('@')) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    if (password.isEmpty) {
      setState(() => _error = 'Password is required.');
      return;
    }
    if (password.length < 6) {
      setState(() => _error = 'Password must be at least 6 characters.');
      return;
    }
    if (_registerMode) {
      if (_confirm.text.isEmpty) {
        setState(() => _error = 'Please confirm the password.');
        return;
      }
      if (_confirm.text != password) {
        setState(() => _error = 'Passwords do not match.');
        return;
      }
    }

    setState(() => _busy = true);
    try {
      if (_registerMode) {
        // Registration signs the new account in automatically, and a new
        // account defaults to regular user access (no users/<UID> document).
        await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );
      } else {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email,
          password: password,
        );
      }
      // AuthGate reacts to authStateChanges() and shows the inventory.
    } on FirebaseAuthException catch (error) {
      setState(() => _error = describeAuthError(error));
    } catch (error) {
      setState(() => _error = describeAuthError(error));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xFFF3F7F5), Color(0xFFEAF2EE)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 24, 18, 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const _BrandHeader(),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFDCE8E3)),
                        boxShadow: const <BoxShadow>[
                          BoxShadow(
                            color: Color(0x140B3B36),
                            blurRadius: 18,
                            offset: Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Text(
                              _registerMode ? 'Create an account' : 'Login',
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _registerMode
                                  ? 'New accounts start with view-only access.'
                                  : 'Sign in to open the inventory.',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFF67807A),
                              ),
                            ),
                            const SizedBox(height: 16),
                            if (_error != null) ...<Widget>[
                              Container(
                                key: const Key('authError'),
                                padding: const EdgeInsets.all(11),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFDECEC),
                                  borderRadius: BorderRadius.circular(12),
                                  border:
                                      Border.all(color: const Color(0xFFF3B7B7)),
                                ),
                                child: Text(
                                  _error!,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF9B1C1C),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            TextFormField(
                              key: const Key('emailField'),
                              controller: _email,
                              enabled: !_busy,
                              keyboardType: TextInputType.emailAddress,
                              autofillHints: const <String>[AutofillHints.email],
                              decoration: const InputDecoration(
                                labelText: 'Email',
                                prefixIcon: Icon(Icons.mail_outline),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              key: const Key('passwordField'),
                              controller: _password,
                              enabled: !_busy,
                              obscureText: true,
                              autofillHints: const <String>[AutofillHints.password],
                              decoration: const InputDecoration(
                                labelText: 'Password',
                                prefixIcon: Icon(Icons.lock_outline),
                              ),
                            ),
                            if (_registerMode) ...<Widget>[
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const Key('confirmField'),
                                controller: _confirm,
                                enabled: !_busy,
                                obscureText: true,
                                decoration: const InputDecoration(
                                  labelText: 'Confirm password',
                                  prefixIcon: Icon(Icons.lock_reset_outlined),
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                            SizedBox(
                              height: 46,
                              child: FilledButton(
                                key: Key(_registerMode
                                    ? 'registerButton'
                                    : 'loginButton'),
                                onPressed: _busy ? null : _submit,
                                child: _busy
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Text(_registerMode
                                        ? 'Create account'
                                        : 'Login'),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextButton(
                              key: Key(_registerMode
                                  ? 'switchToLogin'
                                  : 'switchToRegister'),
                              onPressed: _busy
                                  ? null
                                  : () => _switchMode(
                                      register: !_registerMode),
                              child: Text(
                                _registerMode
                                    ? 'Already registered? Login'
                                    : "Need an account? Create one",
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Authentication identifies the account. '
                      'Firestore rules decide what it may do.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: Color(0xFF67807A)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: const Color(0xFF0B3B36),
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(Icons.inventory_2_outlined,
              color: Colors.white, size: 25),
        ),
        const SizedBox(width: 12),
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Simple Inventory',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
            ),
            Text(
              'Firebase Authentication  •  capulong-flutterfirebase',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF67807A)),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Inventory (admin CRUD / user view only)
// ---------------------------------------------------------------------------

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({
    super.key,
    required this.user,
    required this.isAdmin,
  });

  final User user;
  final bool isAdmin;

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _quantity = TextEditingController();

  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    super.dispose();
  }

  void _snack(String message, {bool error = false}) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: error ? const Color(0xFF9B1C1C) : null,
        ),
      );
  }

  Future<void> _add() async {
    final String? nameError = validateItemName(_name.text);
    if (nameError != null) {
      setState(() => _error = nameError);
      return;
    }
    final String? quantityError = validateQuantity(_quantity.text);
    if (quantityError != null) {
      setState(() => _error = quantityError);
      return;
    }
    final String name = _name.text.trim();
    final int quantity = int.parse(_quantity.text.trim());

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await FirebaseFirestore.instance.collection('items').add(<String, Object>{
        'name': name,
        'quantity': quantity,
      });
      _name.clear();
      _quantity.clear();
      _snack('Added $name with quantity $quantity.');
    } catch (error) {
      _snack('Could not add the item: $error', error: true);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _update(DocumentSnapshot<Map<String, dynamic>> item) async {
    final TextEditingController name = TextEditingController(
        text: item.data()?['name']?.toString() ?? '');
    final TextEditingController quantity = TextEditingController(
        text: item.data()?['quantity']?.toString() ?? '');

    final bool confirmed = await showDialog<bool>(
          context: context,
          builder: (BuildContext context) => AlertDialog(
            title: const Text('Edit item'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TextField(
                  key: const Key('editNameField'),
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Item name'),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('editQuantityField'),
                  controller: quantity,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Quantity'),
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                key: const Key('editCancelButton'),
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const Key('updateItemButton'),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Update item'),
              ),
            ],
          ),
        ) ??
        false;

    if (!confirmed) {
      _snack('Update cancelled. Nothing changed.');
      name.dispose();
      quantity.dispose();
      return;
    }

    final String? nameError = validateItemName(name.text);
    if (nameError != null) {
      _snack(nameError, error: true);
      name.dispose();
      quantity.dispose();
      return;
    }
    final String? quantityError = validateQuantity(quantity.text);
    if (quantityError != null) {
      _snack(quantityError, error: true);
      name.dispose();
      quantity.dispose();
      return;
    }

    try {
      await item.reference.update(<String, Object>{
        'name': name.text.trim(),
        'quantity': int.parse(quantity.text.trim()),
      });
      _snack('Updated ${name.text.trim()} to quantity '
          '${quantity.text.trim()}.');
    } catch (error) {
      _snack('Could not update the item: $error', error: true);
    } finally {
      name.dispose();
      quantity.dispose();
    }
  }

  Future<void> _delete(DocumentSnapshot<Map<String, dynamic>> item) async {
    final String name = item.data()?['name']?.toString() ?? 'this item';
    final bool confirmed = await showDialog<bool>(
          context: context,
          builder: (BuildContext context) => AlertDialog(
            title: Text('Delete $name?'),
            content: const Text(
              'This removes the document from the items collection. '
              'This cannot be undone.',
            ),
            actions: <Widget>[
              TextButton(
                key: const Key('deleteCancelButton'),
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const Key('deleteConfirmButton'),
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF9B1C1C)),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Delete'),
              ),
            ],
          ),
        ) ??
        false;

    if (!confirmed) {
      _snack('Delete cancelled. $name is unchanged.');
      return;
    }
    try {
      await item.reference.delete();
      _snack('Deleted $name.');
    } catch (error) {
      _snack('Could not delete the item: $error', error: true);
    }
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    // AuthGate reacts to authStateChanges() and shows Login again.
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool admin = widget.isAdmin;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B3B36),
        foregroundColor: Colors.white,
        toolbarHeight: 60,
        titleSpacing: 22,
        title: Row(
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.inventory_2_outlined, size: 23),
            ),
            const SizedBox(width: 12),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Simple Inventory',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                ),
                SizedBox(height: 2),
                Text(
                  'Firebase Authentication  •  capulong-flutterfirebase',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFFBFE3DA),
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: <Widget>[
          Container(
            key: const Key('roleLabel'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: admin ? const Color(0xFF155E52) : const Color(0xFF3A4A63),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(
                  color: admin ? const Color(0xFF2A7A6D) : const Color(0xFF56688A)),
            ),
            child: Text(
              admin ? 'ADMIN — full CRUD access' : 'USER — view only',
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            key: const Key('logoutButton'),
            onPressed: _logout,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            icon: const Icon(Icons.logout, size: 18),
            label: const Text('Logout'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xFFF3F7F5), Color(0xFFEAF2EE)],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _accountCard(theme),
                    const SizedBox(height: 12),
                    if (admin) ...<Widget>[
                      _addCard(theme),
                      const SizedBox(height: 12),
                    ],
                    _inventoryCard(theme, admin: admin),
                    const SizedBox(height: 12),
                    Text(
                      admin
                          ? 'Admin writes are allowed by firestore.rules; '
                              'regular accounts are rejected by the rules.'
                          : 'Hiding the controls guides the interface; '
                              'firestore.rules enforce the access.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 11, color: Color(0xFF67807A)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _accountCard(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFDCE8E3)),
      ),
      child: Row(
        children: <Widget>[
          const CircleAvatar(
            backgroundColor: Color(0xFFE3F1ED),
            child: Icon(Icons.person_outline, color: Color(0xFF0F766E)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Signed in as ${widget.user.email ?? 'unknown account'}',
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  'UID ${widget.user.uid}',
                  style: const TextStyle(
                      fontSize: 11, color: Color(0xFF67807A)),
                ),
              ],
            ),
          ),
          Icon(
            widget.isAdmin
                ? Icons.verified_user_outlined
                : Icons.remove_red_eye_outlined,
            color: widget.isAdmin
                ? const Color(0xFF0F766E)
                : const Color(0xFF3A4A63),
          ),
        ],
      ),
    );
  }

  Widget _addCard(ThemeData theme) {
    return Container(
      key: const Key('addItemCard'),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFDCE8E3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text(
            'Add item',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          if (_error != null) ...<Widget>[
            Container(
              key: const Key('itemError'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFDECEC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFF3B7B7)),
              ),
              child: Text(
                _error!,
                style:
                    const TextStyle(fontSize: 12.5, color: Color(0xFF9B1C1C)),
              ),
            ),
            const SizedBox(height: 12),
          ],
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final Widget nameField = TextFormField(
                key: const Key('itemNameField'),
                controller: _name,
                enabled: !_busy,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'Item name',
                  counterText: '',
                  prefixIcon: Icon(Icons.label_outline),
                ),
              );
              final Widget quantityField = TextFormField(
                key: const Key('quantityField'),
                controller: _quantity,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Quantity (0 - 999999)',
                  prefixIcon: Icon(Icons.numbers_outlined),
                ),
              );
              final Widget addButton = SizedBox(
                height: 56,
                child: FilledButton.icon(
                  key: const Key('addItemButton'),
                  onPressed: _busy ? null : _add,
                  icon: const Icon(Icons.add),
                  label: const Text('Add item'),
                ),
              );

              if (constraints.maxWidth < 620) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    nameField,
                    const SizedBox(height: 12),
                    quantityField,
                    const SizedBox(height: 12),
                    addButton,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(flex: 5, child: nameField),
                  const SizedBox(width: 12),
                  Expanded(flex: 3, child: quantityField),
                  const SizedBox(width: 12),
                  addButton,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _inventoryCard(ThemeData theme, {required bool admin}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFDCE8E3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Text(
                'Inventory',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              Text(
                admin ? 'Admin view' : 'View only',
                style: const TextStyle(fontSize: 11.5, color: Color(0xFF67807A)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('items')
                .orderBy('name')
                .snapshots(),
            builder: (BuildContext context,
                AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snapshot) {
              if (snapshot.hasError) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Text(
                    'Could not load the items: ${snapshot.error}',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                );
              }
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 22),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs =
                  snapshot.data!.docs;
              if (docs.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 22),
                  child: Text(
                    'No items yet.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: Color(0xFF67807A)),
                  ),
                );
              }
              return Column(
                children: docs
                    .map((QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
                        _itemTile(doc, admin: admin))
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _itemTile(QueryDocumentSnapshot<Map<String, dynamic>> doc,
      {required bool admin}) {
    final Map<String, dynamic> data = doc.data();
    final String name = data['name']?.toString() ?? '(no name)';
    final Object quantity = data['quantity'] ?? 0;

    return Container(
      key: Key('item_${doc.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FBF9),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFE2EDE8)),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: const Color(0xFFE3F1ED),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.inventory_2_outlined,
                size: 18, color: Color(0xFF0F766E)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  name,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  'Quantity: $quantity',
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFF67807A)),
                ),
              ],
            ),
          ),
          if (admin) ...<Widget>[
            OutlinedButton(
              key: Key('edit_${doc.id}'),
              onPressed: () => _update(doc),
              child: const Text('Edit'),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              key: Key('delete_${doc.id}'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF9B1C1C),
                side: const BorderSide(color: Color(0xFFF3B7B7)),
              ),
              onPressed: () => _delete(doc),
              child: const Text('Delete'),
            ),
          ],
        ],
      ),
    );
  }
}
