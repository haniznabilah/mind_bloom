import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'firebase_options.dart';

final GlobalKey<ScaffoldMessengerState> messengerKey =
    GlobalKey<ScaffoldMessengerState>();

const List<String> kMonths = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July',
  'August', 'September', 'October', 'November', 'December'
];
const List<String> kWeekdays = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'
];

String fmtDate(DateTime d) => '${d.day} ${kMonths[d.month - 1]} ${d.year}';
String fmtFullDate(DateTime d) => '${kWeekdays[d.weekday - 1]}, ${fmtDate(d)}';
String fmtShort(DateTime d) => '${d.day} ${kMonths[d.month - 1].substring(0, 3)}';
String fmtTime(DateTime d) =>
    '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';
bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

MoodType? moodFromName(Object? name) {
  for (final m in MoodType.values) {
    if (m.name == name) return m;
  }
  return null;
}

// ============================================================================
// COLOR PALETTE & DESIGN SYSTEM (MODERN NATURE WELLNESS)
// ============================================================================
class AppColors {
  static const Color warmCream = Color(0xFFF7F5EF);
  static const Color sageGreen = Color(0xFFE9EEE5);
  static const Color mutedGreen = Color(0xFFA9BDB0);
  static const Color dustyBlue = Color(0xFFDCE7EF);
  static const Color softLavender = Color(0xFFE6E1F0);
  static const Color deepForest = Color(0xFF39483F);

  static const Color textPrimary = deepForest;
  static const Color textSecondary = Color(0xFF66756C);
  static const Color cardBg = Colors.white;
  static const Color inputBg = Color(0xFFFBFAF7);
  static const Color border = Color(0xFFE2E6DE);
  static const Color errorBg = Color(0xFFF7EDED);
  static const Color errorText = Color(0xFF9C3D3D);

  static List<BoxShadow> get softShadow => [
        BoxShadow(
          color: deepForest.withValues(alpha: 0.055),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ];

  static List<BoxShadow> get navShadow => [
        BoxShadow(
          color: deepForest.withValues(alpha: 0.12),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
      ];
}

// ============================================================================
// DATA MODELS & ENUMS
// ============================================================================
enum MoodType {
  happy('Happy', '😊', Icons.sentiment_very_satisfied_rounded, AppColors.sageGreen),
  calm('Calm', '😌', Icons.sentiment_satisfied_rounded, AppColors.dustyBlue),
  sad('Sad', '😔', Icons.sentiment_dissatisfied_rounded, AppColors.softLavender),
  anxious('Anxious', '😰', Icons.sentiment_neutral_rounded, AppColors.mutedGreen),
  tired('Tired', '🥱', Icons.sentiment_very_dissatisfied_rounded, Color(0xFFE6E4DC));

  final String label;
  final String emoji;
  final IconData icon;
  final Color color;

  const MoodType(this.label, this.emoji, this.icon, this.color);
}

class UserProfile {
  String name;
  String email;
  bool isLoggedIn;
  bool dailyReminder;
  String reminderTime;

  UserProfile({
    required this.name,
    required this.email,
    this.isLoggedIn = false,
    this.dailyReminder = true,
    this.reminderTime = '8:00 PM',
  });
}

class MoodEntry {
  final String id;
  MoodType mood;
  DateTime timestamp;
  String note;

  MoodEntry({
    required this.id,
    required this.mood,
    required this.timestamp,
    required this.note,
  });
}

class JournalEntry {
  final String id;
  String title;
  String reflection;
  DateTime timestamp;
  MoodType? mood;
  Uint8List? photo;

  JournalEntry({
    required this.id,
    required this.title,
    required this.reflection,
    required this.timestamp,
    this.mood,
    this.photo,
  });
}

class SelfCareActivity {
  final String id;
  final String title;
  final int durationMinutes;
  final String tag;
  final String description;
  final List<String> steps;
  final IconData icon;
  final MoodType recommendedMood;
  bool isCompleted;

  SelfCareActivity({
    required this.id,
    required this.title,
    required this.durationMinutes,
    required this.tag,
    required this.description,
    required this.steps,
    required this.icon,
    required this.recommendedMood,
    this.isCompleted = false,
  });
}

class GardenState {
  double progress; // 0.0 to 1.0
  DateTime? lastWatered;
  DateTime? lastSunlight;

  GardenState({
    this.progress = 0.15,
    this.lastWatered,
    this.lastSunlight,
  });

  String get stageName {
    if (progress < 0.34) return 'Seedling';
    if (progress < 0.67) return 'Growing Plant';
    return 'Thriving Plant';
  }

  int get stageIndex {
    if (progress < 0.34) return 1;
    if (progress < 0.67) return 2;
    return 3;
  }

  String get nextStageText {
    if (stageIndex == 1) return 'Stage 1 of 3 · Next up: Growing Plant';
    if (stageIndex == 2) return 'Stage 2 of 3 · Next up: Thriving Plant';
    return 'Stage 3 of 3 · Full growth achieved';
  }
}

// ============================================================================
// STATE MANAGEMENT (APP DATA STATE WITH FIREBASE AUTH)
// ============================================================================
class AppDataState extends ChangeNotifier {
  UserProfile user = UserProfile(
    name: '',
    email: '',
    isLoggedIn: false,
  );

  GardenState garden = GardenState(progress: 0.15);

  List<MoodEntry> moodEntries = [];
  List<JournalEntry> journalEntries = [];

  StreamSubscription<User?>? _authSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _moodSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _journalSub;
  Timer? _clock;
  String? _uid;
  DateTime _lastTick = DateTime.now();

  AppDataState() {
    _authSub = FirebaseAuth.instance.authStateChanges().listen(_onAuthChanged);
    _syncFirebaseUser();
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      final now = DateTime.now();
      if (!sameDay(now, _lastTick) || now.hour != _lastTick.hour) {
        _lastTick = now;
        notifyListeners();
      }
    });
  }

  CollectionReference<Map<String, dynamic>> _col(String name) =>
      FirebaseFirestore.instance.collection('users').doc(_uid).collection(name);

  void _stopListening() {
    _moodSub?.cancel();
    _journalSub?.cancel();
    _uid = null;
    moodEntries = [];
    journalEntries = [];
  }

  void _onAuthChanged(User? firebaseUser) {
    if (firebaseUser?.uid == _uid) return;
    _stopListening();
    for (var a in activities) {
      a.isCompleted = false;
    }
    garden = GardenState(progress: 0.15);
    _syncFirebaseUser();
    if (firebaseUser != null) {
      _uid = firebaseUser.uid;
      _moodSub = _col('moods')
          .orderBy('timestamp', descending: true)
          .snapshots()
          .listen((snap) {
        moodEntries = snap.docs.map((d) {
          final data = d.data();
          return MoodEntry(
            id: d.id,
            mood: moodFromName(data['mood']) ?? MoodType.calm,
            timestamp: (data['timestamp'] as Timestamp).toDate(),
            note: data['note'] as String? ?? '',
          );
        }).toList();
        notifyListeners();
      }, onError: _showDataError);
      _journalSub = _col('journals')
          .orderBy('timestamp', descending: true)
          .snapshots()
          .listen((snap) {
        journalEntries = snap.docs.map((d) {
          final data = d.data();
          return JournalEntry(
            id: d.id,
            title: data['title'] as String? ?? '',
            reflection: data['reflection'] as String? ?? '',
            timestamp: (data['timestamp'] as Timestamp).toDate(),
            mood: moodFromName(data['mood']),
            photo: (data['photo'] as Blob?)?.bytes,
          );
        }).toList();
        notifyListeners();
      }, onError: _showDataError);
    }
    notifyListeners();
  }

  void _showDataError(Object error) {
    debugPrint('Firestore error: $error');
    messengerKey.currentState?.showSnackBar(const SnackBar(
        content: Text('Could not sync your data. Please try again.')));
  }

  void _write(Future<void> Function() action) {
    if (_uid == null) return;
    action().catchError(_showDataError);
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _clock?.cancel();
    _stopListening();
    super.dispose();
  }

  void _syncFirebaseUser() {
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser != null) {
        user.email = currentUser.email ?? '';
        user.name = (currentUser.displayName != null &&
                currentUser.displayName!.isNotEmpty)
            ? currentUser.displayName!
            : (user.email.contains('@') ? user.email.split('@').first : 'User');
        user.isLoggedIn = true;
      } else {
        user.isLoggedIn = false;
      }
    } catch (_) {
      user.isLoggedIn = false;
    }
  }

  List<SelfCareActivity> activities = [
    SelfCareActivity(
      id: 'a1',
      title: 'Breathing',
      durationMinutes: 3,
      tag: 'NO EQUIPMENT',
      description:
          'Take a short pause and bring your attention back to your breath.',
      steps: [
        '1. Get comfortable\nLet your shoulders relax.',
        '2. Breathe gently\nBreathe in and out at an easy pace.',
        '3. Notice and return\nBring your focus back to your next breath.',
      ],
      icon: Icons.air_rounded,
      recommendedMood: MoodType.anxious,
      isCompleted: false,
    ),
    SelfCareActivity(
      id: 'a2',
      title: 'Grounding',
      durationMinutes: 5,
      tag: 'MINDFULNESS',
      description: 'Focus on your physical senses to feel present and steady.',
      steps: [
        '1. 5 Things you see\nNotice 5 distinct objects in your room.',
        '2. 4 Things you touch\nFeel the surface beneath your hands.',
        '3. 3 Things you hear\nListen closely to quiet ambient sounds.',
      ],
      icon: Icons.filter_center_focus_rounded,
      recommendedMood: MoodType.anxious,
    ),
    SelfCareActivity(
      id: 'a3',
      title: 'Gratitude',
      durationMinutes: 3,
      tag: 'REFLECTION',
      description:
          'Reflect on three small moments that brought clarity to your day.',
      steps: [
        '1. Pause & recall\nThink about moments that stood out positively.',
        '2. Express thanks\nWrite or hold appreciation in your mind.',
        '3. Reset focus\nLet a steady sense of calm settle in.',
      ],
      icon: Icons.auto_awesome_outlined,
      recommendedMood: MoodType.sad,
    ),
    SelfCareActivity(
      id: 'a4',
      title: 'Body Scan',
      durationMinutes: 8,
      tag: 'RELAXATION',
      description: 'Slowly scan from head to toe, releasing physical tension.',
      steps: [
        '1. Head & neck\nSoftly release tightness in your jaw.',
        '2. Chest & shoulders\nFeel each steady breath fill your chest.',
        '3. Legs & feet\nUnclench your toes and rest deeply.',
      ],
      icon: Icons.accessibility_new_rounded,
      recommendedMood: MoodType.tired,
    ),
    SelfCareActivity(
      id: 'a5',
      title: 'Stretch',
      durationMinutes: 5,
      tag: 'MOVEMENT',
      description:
          'Perform light body stretches to wake up your muscles and posture.',
      steps: [
        '1. Neck rolls\nTilt head gently left, right, and in smooth circles.',
        '2. Arm reaches\nReach arms straight overhead toward the sky.',
        '3. Spine twist\nRotate your upper body gently from side to side.',
      ],
      icon: Icons.directions_run_rounded,
      recommendedMood: MoodType.tired,
    ),
    SelfCareActivity(
      id: 'a6',
      title: 'Mindful Tea',
      durationMinutes: 5,
      tag: 'SENSORY',
      description:
          'Engage all five senses while sipping a soothing warm beverage.',
      steps: [
        '1. Feel warmth\nHold the cup in both hands and feel the heat.',
        '2. Inhale aroma\nTake in the comforting fragrance deeply.',
        '3. Sip slowly\nEnjoy each sip without rushing.',
      ],
      icon: Icons.emoji_food_beverage_rounded,
      recommendedMood: MoodType.calm,
    ),
  ];

  MoodEntry? get latestMood =>
      moodEntries.isNotEmpty ? moodEntries.first : null;

  JournalEntry? get latestJournal =>
      journalEntries.isNotEmpty ? journalEntries.first : null;

  SelfCareActivity get suggestedActivity {
    final currentMood = latestMood?.mood ?? MoodType.calm;
    return activities.firstWhere(
      (act) => act.recommendedMood == currentMood,
      orElse: () => activities.first,
    );
  }

  int get completedActivitiesCount =>
      activities.where((a) => a.isCompleted).length;

  String _handleAuthException(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return 'The email address format is invalid. Please check and try again.';
      case 'user-not-found':
        return 'No account found with this email address. Please register first.';
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect login credentials. Please check your email and password.';
      case 'email-already-in-use':
        return 'The email address is already in use by another account.';
      case 'weak-password':
        return 'The password provided is too weak. Please use at least 6 characters.';
      case 'user-disabled':
        return 'This user account has been disabled.';
      case 'operation-not-allowed':
        return 'Email/password authentication is not enabled in Firebase.';
      default:
        return e.message ?? 'Authentication failed. Please check your credentials.';
    }
  }

  Future<String?> loginWithFirebase(String email, String password) async {
    try {
      final credential = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      if (credential.user != null) {
        user.email = credential.user!.email ?? email;
        user.name = (credential.user!.displayName != null &&
                credential.user!.displayName!.isNotEmpty)
            ? credential.user!.displayName!
            : (email.contains('@') ? email.split('@').first : 'User');
        user.isLoggedIn = true;
        notifyListeners();
        return null;
      }
      return 'Failed to log in. Please try again.';
    } on FirebaseAuthException catch (e) {
      return _handleAuthException(e);
    } catch (e) {
      return 'An unexpected error occurred. Please check your connection.';
    }
  }

  Future<String?> registerWithFirebase(
      String email, String password, String name) async {
    try {
      final credential = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      if (credential.user != null) {
        await credential.user!.updateDisplayName(name);
        user.email = email;
        user.name = name;
        user.isLoggedIn = true;
        notifyListeners();
        return null;
      }
      return 'Failed to create account. Please try again.';
    } on FirebaseAuthException catch (e) {
      return _handleAuthException(e);
    } catch (e) {
      return 'An unexpected error occurred. Please try again.';
    }
  }

  Future<void> logout() async {
    _stopListening();
    await FirebaseAuth.instance.signOut();
    user.isLoggedIn = false;
    user.name = '';
    user.email = '';
    moodEntries.clear();
    journalEntries.clear();
    for (var a in activities) {
      a.isCompleted = false;
    }
    garden.progress = 0.15;
    notifyListeners();
  }

  void updateName(String newName) {
    user.name = newName;
    FirebaseAuth.instance.currentUser?.updateDisplayName(newName);
    notifyListeners();
  }

  void updateReminder(bool enabled, String time) {
    user.dailyReminder = enabled;
    user.reminderTime = time;
    notifyListeners();
  }

  void addMoodEntry(MoodType mood, String note, {DateTime? date}) {
    _write(() => _col('moods').doc().set({
          'mood': mood.name,
          'note': note,
          'timestamp': Timestamp.fromDate(date ?? DateTime.now()),
        }));
    addGardenProgress(0.02);
  }

  void editMoodEntry(String id, MoodType mood, String note) {
    _write(() => _col('moods').doc(id).update({'mood': mood.name, 'note': note}));
  }

  void deleteMoodEntry(String id) {
    _write(() => _col('moods').doc(id).delete());
  }

  void addJournalEntry(String title, String reflection,
      {MoodType? mood, Uint8List? photo}) {
    _write(() => _col('journals').doc().set({
          'title': title,
          'reflection': reflection,
          'mood': mood?.name,
          'photo': photo == null ? null : Blob(photo),
          'timestamp': Timestamp.fromDate(DateTime.now()),
        }));
    addGardenProgress(0.03);
  }

  void editJournalEntry(String id, String title, String reflection,
      MoodType? mood, Uint8List? photo) {
    _write(() => _col('journals').doc(id).update({
          'title': title,
          'reflection': reflection,
          'mood': mood?.name,
          'photo': photo == null ? null : Blob(photo),
        }));
  }

  void deleteJournalEntry(String id) {
    _write(() => _col('journals').doc(id).delete());
  }

  void markActivityComplete(String id) {
    final idx = activities.indexWhere((a) => a.id == id);
    if (idx != -1 && !activities[idx].isCompleted) {
      activities[idx].isCompleted = true;
      addGardenProgress(0.05);
      notifyListeners();
    }
  }

  void addGardenProgress(double delta) {
    garden.progress = (garden.progress + delta).clamp(0.0, 1.0);
    notifyListeners();
  }

  void waterPlant() {
    garden.lastWatered = DateTime.now();
    addGardenProgress(0.05);
  }

  void sunlightPlant() {
    garden.lastSunlight = DateTime.now();
    addGardenProgress(0.05);
  }

  void resetProgress() {
    garden.progress = 0.15;
    for (final e in List<MoodEntry>.of(moodEntries)) {
      deleteMoodEntry(e.id);
    }
    for (var a in activities) {
      a.isCompleted = false;
    }
    notifyListeners();
  }
}

class AppStateProvider extends InheritedNotifier<AppDataState> {
  const AppStateProvider({
    super.key,
    required AppDataState notifier,
    required super.child,
  }) : super(notifier: notifier);

  static AppDataState of(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<AppStateProvider>()!
        .notifier!;
  }
}

// ============================================================================
// MAIN APPLICATION ENTRY POINT WITH FIREBASE INITIALIZATION
// ============================================================================
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const MindBloomApp());
}

class MindBloomApp extends StatefulWidget {
  const MindBloomApp({super.key});

  @override
  State<MindBloomApp> createState() => _MindBloomAppState();
}

class _MindBloomAppState extends State<MindBloomApp> {
  final AppDataState _dataState = AppDataState();

  @override
  Widget build(BuildContext context) {
    return AppStateProvider(
      notifier: _dataState,
      child: MaterialApp(
        title: 'MindBloom',
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: messengerKey,
        theme: ThemeData(
          useMaterial3: true,
          scaffoldBackgroundColor: AppColors.warmCream,
          colorScheme: ColorScheme.fromSeed(
            seedColor: AppColors.deepForest,
            primary: AppColors.deepForest,
            secondary: AppColors.mutedGreen,
            surface: AppColors.cardBg,
          ),
          textTheme: GoogleFonts.plusJakartaSansTextTheme(
            ThemeData.light().textTheme,
          ).copyWith(
            displayLarge: GoogleFonts.plusJakartaSans(
              fontSize: 32,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              height: 1.2,
              color: AppColors.textPrimary,
            ),
            headlineMedium: GoogleFonts.plusJakartaSans(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              height: 1.25,
              color: AppColors.textPrimary,
            ),
            titleLarge: GoogleFonts.plusJakartaSans(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              height: 1.3,
              color: AppColors.textPrimary,
            ),
            titleMedium: GoogleFonts.plusJakartaSans(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.1,
              height: 1.35,
              color: AppColors.textPrimary,
            ),
            bodyLarge: GoogleFonts.plusJakartaSans(
              fontSize: 15,
              fontWeight: FontWeight.w400,
              height: 1.55,
              color: AppColors.textPrimary,
            ),
            bodyMedium: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              fontWeight: FontWeight.w400,
              height: 1.5,
              color: AppColors.textPrimary,
            ),
            bodySmall: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w400,
              height: 1.4,
              color: AppColors.textSecondary,
            ),
            labelLarge: GoogleFonts.plusJakartaSans(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.1,
              color: AppColors.textPrimary,
            ),
            labelMedium: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
              color: AppColors.textSecondary,
            ),
            labelSmall: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.8,
              color: AppColors.textSecondary,
            ),
          ).apply(
            bodyColor: AppColors.textPrimary,
            displayColor: AppColors.textPrimary,
          ),
          appBarTheme: AppBarTheme(
            backgroundColor: AppColors.warmCream,
            elevation: 0,
            scrolledUnderElevation: 0,
            centerTitle: true,
            iconTheme: const IconThemeData(color: AppColors.deepForest),
            titleTextStyle: GoogleFonts.plusJakartaSans(
              color: AppColors.deepForest,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          snackBarTheme: SnackBarThemeData(
            backgroundColor: AppColors.deepForest,
            contentTextStyle: GoogleFonts.plusJakartaSans(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: AppColors.cardBg,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            hintStyle: GoogleFonts.plusJakartaSans(
              color: AppColors.textSecondary,
              fontSize: 14,
              fontWeight: FontWeight.w400,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppColors.deepForest, width: 1.5),
            ),
          ),
          dialogTheme: DialogThemeData(
            backgroundColor: AppColors.cardBg,
            titleTextStyle: GoogleFonts.plusJakartaSans(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              color: AppColors.deepForest,
            ),
            contentTextStyle: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              fontWeight: FontWeight.w400,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
          elevatedButtonTheme: ElevatedButtonThemeData(
            style: ElevatedButton.styleFrom(
              shape: const StadiumBorder(),
              elevation: 0,
              textStyle: GoogleFonts.plusJakartaSans(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.1,
              ),
            ),
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              shape: const StadiumBorder(),
              side: const BorderSide(color: AppColors.border, width: 1.2),
              textStyle: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.1,
              ),
            ),
          ),
          textButtonTheme: TextButtonThemeData(
            style: TextButton.styleFrom(
              textStyle: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          bottomNavigationBarTheme: BottomNavigationBarThemeData(
            selectedLabelStyle: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.1,
            ),
            unselectedLabelStyle: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.1,
            ),
          ),
        ),
        initialRoute: '/splash',
        routes: {
          '/splash': (context) => const SplashScreen(),
          '/login': (context) => const LoginScreen(),
          '/register': (context) => const RegistrationScreen(),
          '/main': (context) => const MainNavigationShell(),
          '/mood_checkin': (context) => const MoodCheckInScreen(),
          '/mood_calendar': (context) => const MoodCalendarScreen(),
          '/monthly_summary': (context) => const MonthlySummaryScreen(),
          '/add_journal': (context) => const AddEditJournalScreen(),
          '/garden_main': (context) => const GardenMainScreen(),
          '/garden_gameplay': (context) => const GardenGameplayScreen(),
        },
      ),
    );
  }
}

// ============================================================================
// REUSABLE CUSTOM UI WIDGETS
// ============================================================================

// Minimal Botanical Plant Widget (Seedling -> Growing Plant -> Thriving Plant)
class PlantWidget extends StatelessWidget {
  final double progress;
  final double size;

  const PlantWidget({super.key, required this.progress, this.size = 140});

  @override
  Widget build(BuildContext context) {
    int stage = progress < 0.34 ? 1 : (progress < 0.67 ? 2 : 3);
    return CustomPaint(
      size: Size(size, size * 1.15),
      painter: PlantPainter(stage: stage, progress: progress),
    );
  }
}

class PlantPainter extends CustomPainter {
  final int stage;
  final double progress;

  PlantPainter({required this.stage, required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final potTopY = size.height * 0.66;
    final potBottomY = size.height * 0.90;

    final outlinePaint = Paint()
      ..color = AppColors.deepForest
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final potFill = Paint()
      ..color = AppColors.sageGreen
      ..style = PaintingStyle.fill;

    final rimFill = Paint()
      ..color = AppColors.mutedGreen
      ..style = PaintingStyle.fill;

    final soilFill = Paint()
      ..color = AppColors.deepForest.withValues(alpha: 0.14)
      ..style = PaintingStyle.fill;

    // Subtle background circle halo
    canvas.drawCircle(
      Offset(cx, size.height * 0.45),
      size.width * 0.36,
      Paint()..color = AppColors.sageGreen.withValues(alpha: 0.7),
    );

    // Pot body
    final potPath = Path()
      ..moveTo(cx - size.width * 0.17, potTopY)
      ..lineTo(cx + size.width * 0.17, potTopY)
      ..lineTo(cx + size.width * 0.12, potBottomY)
      ..lineTo(cx - size.width * 0.12, potBottomY)
      ..close();
    canvas.drawPath(potPath, potFill);
    canvas.drawPath(potPath, outlinePaint);

    // Pot rim
    final rimRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(cx, potTopY - 3),
        width: size.width * 0.40,
        height: 10,
      ),
      const Radius.circular(5),
    );
    canvas.drawRRect(rimRect, rimFill);
    canvas.drawRRect(rimRect, outlinePaint);

    // Soil line
    canvas.drawLine(
      Offset(cx - size.width * 0.14, potTopY - 8),
      Offset(cx + size.width * 0.14, potTopY - 8),
      soilFill..strokeWidth = 3,
    );

    // Helper to draw a clean minimal botanical leaf
    void drawLeaf(Offset base, double length, double width, double angleRad, Color fill) {
      canvas.save();
      canvas.translate(base.dx, base.dy);
      canvas.rotate(angleRad);
      final leaf = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(-width, -length * 0.55, 0, -length)
        ..quadraticBezierTo(width, -length * 0.55, 0, 0);
      canvas.drawPath(leaf, Paint()..color = fill);
      canvas.drawPath(leaf, outlinePaint);
      // Center vein
      canvas.drawLine(
        Offset(0, -2),
        Offset(0, -length * 0.75),
        Paint()
          ..color = AppColors.deepForest.withValues(alpha: 0.4)
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round,
      );
      canvas.restore();
    }

    final stemBase = Offset(cx, potTopY - 8);
    final stemHeight = stage == 1
        ? size.height * 0.22
        : (stage == 2 ? size.height * 0.34 : size.height * 0.42);
    final stemTop = Offset(cx, stemBase.dy - stemHeight);

    // Main stem
    final stemPath = Path()
      ..moveTo(stemBase.dx, stemBase.dy)
      ..quadraticBezierTo(
        cx - (stage == 1 ? 2 : 5),
        stemBase.dy - stemHeight * 0.5,
        stemTop.dx,
        stemTop.dy,
      );
    canvas.drawPath(stemPath, outlinePaint..strokeWidth = 2.6);

    // Stage-based foliage
    if (stage == 1) {
      drawLeaf(Offset(cx, stemBase.dy - stemHeight * 0.45), size.height * 0.16,
          size.width * 0.08, -0.75, AppColors.mutedGreen);
      drawLeaf(Offset(cx, stemBase.dy - stemHeight * 0.55), size.height * 0.15,
          size.width * 0.075, 0.75, AppColors.sageGreen);
      drawLeaf(stemTop, size.height * 0.12, size.width * 0.06, 0.0,
          AppColors.mutedGreen);
    } else if (stage == 2) {
      drawLeaf(Offset(cx, stemBase.dy - stemHeight * 0.30), size.height * 0.18,
          size.width * 0.09, -0.85, AppColors.mutedGreen);
      drawLeaf(Offset(cx, stemBase.dy - stemHeight * 0.38), size.height * 0.17,
          size.width * 0.085, 0.85, AppColors.dustyBlue);
      drawLeaf(Offset(cx, stemBase.dy - stemHeight * 0.68), size.height * 0.17,
          size.width * 0.08, -0.55, AppColors.sageGreen);
      drawLeaf(Offset(cx, stemBase.dy - stemHeight * 0.72), size.height * 0.16,
          size.width * 0.075, 0.55, AppColors.mutedGreen);
      drawLeaf(stemTop, size.height * 0.16, size.width * 0.07, 0.0,
          AppColors.deepForest.withValues(alpha: 0.78));
    } else {
      drawLeaf(Offset(cx, stemBase.dy - stemHeight * 0.25), size.height * 0.21,
          size.width * 0.10, -0.95, AppColors.mutedGreen);
      drawLeaf(Offset(cx, stemBase.dy - stemHeight * 0.30), size.height * 0.20,
          size.width * 0.095, 0.95, AppColors.dustyBlue);
      drawLeaf(Offset(cx, stemBase.dy - stemHeight * 0.55), size.height * 0.19,
          size.width * 0.09, -0.68, AppColors.sageGreen);
      drawLeaf(Offset(cx, stemBase.dy - stemHeight * 0.60), size.height * 0.19,
          size.width * 0.09, 0.68, AppColors.softLavender);
      drawLeaf(Offset(cx, stemBase.dy - stemHeight * 0.82), size.height * 0.17,
          size.width * 0.075, -0.35, AppColors.mutedGreen);
      drawLeaf(Offset(cx, stemBase.dy - stemHeight * 0.84), size.height * 0.17,
          size.width * 0.075, 0.35, AppColors.dustyBlue);
      drawLeaf(stemTop, size.height * 0.18, size.width * 0.08, 0.0,
          AppColors.deepForest.withValues(alpha: 0.82));
    }
  }

  @override
  bool shouldRepaint(covariant PlantPainter oldDelegate) =>
      oldDelegate.stage != stage || oldDelegate.progress != progress;
}

// Consistent Section Heading Widget
class SectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;

  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: AppColors.textPrimary,
              ),
            ),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 2.0),
                child: Text(
                  subtitle!,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
          ],
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

// Consistent Primary Button (Deep Forest)
class PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  final IconData? icon;
  final Color backgroundColor;
  final Color textColor;
  final bool isLoading;

  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.backgroundColor = AppColors.deepForest,
    this.textColor = Colors.white,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: backgroundColor,
          foregroundColor: textColor,
          elevation: 0,
          shape: const StadiumBorder(),
        ),
        onPressed: isLoading ? null : onPressed,
        child: isLoading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: Colors.white,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 20, color: textColor),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.1,
                      color: textColor,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

// ============================================================================
// SCREEN 01: SPLASH SCREEN
// ============================================================================
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateProvider.of(context);

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Spacer(),
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: AppColors.border),
                ),
                child: const PlantWidget(progress: 0.72, size: 150),
              ),
              const SizedBox(height: 32),
              Text(
                'MindBloom',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: AppColors.deepForest,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'A calm space to check in, reflect, and grow steadily.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
              const Spacer(),
              PrimaryButton(
                label: 'Get Started',
                onPressed: () {
                  if (state.user.isLoggedIn) {
                    Navigator.pushReplacementNamed(context, '/main');
                  } else {
                    Navigator.pushReplacementNamed(context, '/login');
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// SCREEN 02: LOGIN SCREEN WITH FIREBASE AUTH
// ============================================================================
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _errorMsg;

  void _handleLogin() async {
    final email = _emailController.text.trim();
    final pass = _passwordController.text.trim();

    if (email.isEmpty || pass.isEmpty) {
      setState(() => _errorMsg = 'Please enter both email and password.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    final state = AppStateProvider.of(context);
    final error = await state.loginWithFirebase(email, pass);

    if (mounted) {
      setState(() => _isLoading = false);
      if (error != null) {
        setState(() => _errorMsg = error);
      } else {
        Navigator.pushReplacementNamed(context, '/main');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.warmCream,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            children: [
              const SizedBox(height: 24),
              const PlantWidget(progress: 0.65, size: 100),
              const SizedBox(height: 18),
              Text(
                'Welcome back',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: AppColors.deepForest,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Sign in to continue to MindBloom.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
              ),
              const SizedBox(height: 32),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Email',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(hintText: 'you@example.com'),
              ),
              const SizedBox(height: 18),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Password',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _passwordController,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  hintText: 'Enter your password',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: AppColors.textSecondary,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
              ),
              if (_errorMsg != null) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.errorBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.errorText.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    _errorMsg!,
                    style: const TextStyle(color: AppColors.errorText, fontSize: 13),
                  ),
                ),
              ],
              const SizedBox(height: 28),
              PrimaryButton(
                label: 'Log in',
                isLoading: _isLoading,
                onPressed: _handleLogin,
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('New here? ',
                      style: TextStyle(color: AppColors.textSecondary)),
                  GestureDetector(
                    onTap: () => Navigator.pushNamed(context, '/register'),
                    child: const Text(
                      'Create an account',
                      style: TextStyle(
                        color: AppColors.deepForest,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// SCREEN 03: REGISTRATION SCREEN WITH FIREBASE AUTH
// ============================================================================
class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({super.key});

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passController = TextEditingController();
  final _confirmPassController = TextEditingController();
  bool _obscurePass = true;
  bool _isLoading = false;
  String? _errorMessage;

  void _handleRegister() async {
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final pass = _passController.text.trim();
    final confirm = _confirmPassController.text.trim();

    if (name.isEmpty || email.isEmpty || pass.isEmpty) {
      setState(() => _errorMessage = 'Please fill out all required fields.');
      return;
    }

    if (pass != confirm) {
      setState(() => _errorMessage =
          "Passwords don't match\nCheck both password fields.");
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final state = AppStateProvider.of(context);
    final error = await state.registerWithFirebase(email, pass, name);

    if (mounted) {
      setState(() => _isLoading = false);
      if (error != null) {
        setState(() => _errorMessage = error);
      } else {
        Navigator.pushNamedAndRemoveUntil(context, '/main', (route) => false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Create account',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Name',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 6),
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(hintText: 'Your Name'),
              ),
              const SizedBox(height: 16),
              const Text('Personal email',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 6),
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(hintText: 'you@example.com'),
              ),
              const SizedBox(height: 16),
              const Text('Password',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 6),
              TextField(
                controller: _passController,
                obscureText: _obscurePass,
                decoration: InputDecoration(
                  hintText: 'Enter a password',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePass
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: AppColors.textSecondary,
                    ),
                    onPressed: () => setState(() => _obscurePass = !_obscurePass),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text('Confirm password',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 6),
              TextField(
                controller: _confirmPassController,
                obscureText: _obscurePass,
                decoration: InputDecoration(
                  hintText: 'Re-enter your password',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePass
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: AppColors.textSecondary,
                    ),
                    onPressed: () => setState(() => _obscurePass = !_obscurePass),
                  ),
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.errorBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.errorText.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: const TextStyle(color: AppColors.errorText, fontSize: 13),
                  ),
                ),
              ],
              const SizedBox(height: 32),
              PrimaryButton(
                label: 'Create account',
                isLoading: _isLoading,
                onPressed: _handleRegister,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// MAIN NAVIGATION SHELL (BOTTOM BAR WITH 5 TABS)
// ============================================================================
class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({super.key});

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell> {
  int _currentIndex = 0;

  final List<Widget> _screens = const [
    HomeScreen(),
    MoodHistoryScreen(),
    JournalListScreen(),
    SelfCareScreen(),
    ProfileScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: _screens,
      ),
      extendBody: true,
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: Container(
          height: 68,
          decoration: BoxDecoration(
            color: AppColors.cardBg.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: AppColors.border),
            boxShadow: AppColors.navShadow,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _navItem(0, Icons.home_outlined, Icons.home_rounded, 'Home'),
              _navItem(1, Icons.sentiment_satisfied_outlined,
                  Icons.sentiment_satisfied_rounded, 'Mood'),
              _navItem(2, Icons.menu_book_outlined,
                  Icons.menu_book_rounded, 'Journal'),
              _navItem(3, Icons.spa_outlined, Icons.spa_rounded, 'Self-care'),
              _navItem(4, Icons.person_outline_rounded,
                  Icons.person_rounded, 'Profile'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navItem(
      int index, IconData icon, IconData activeIcon, String label) {
    final isActive = _currentIndex == index;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _currentIndex = index),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              padding: EdgeInsets.symmetric(
                horizontal: isActive ? 14 : 8,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: isActive ? AppColors.deepForest : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Icon(
                isActive ? activeIcon : icon,
                size: 21,
                color: isActive ? Colors.white : AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 10.5,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                color:
                    isActive ? AppColors.deepForest : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// SCREEN 04: HOME DASHBOARD
// ============================================================================
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  String _formatCurrentDate() => fmtFullDate(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final state = AppStateProvider.of(context);
    final user = state.user;
    final garden = state.garden;
    final suggested = state.suggestedActivity;
    final latestJournal = state.latestJournal;

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 104),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Reference-inspired curved hero header in Deep Forest
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 56, 20, 24),
              decoration: const BoxDecoration(
                color: AppColors.deepForest,
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(30),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.person_rounded,
                          color: Colors.white, size: 22),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Hello, ${user.name.isNotEmpty ? user.name : 'Friend'}',
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          _formatCurrentDate().toUpperCase(),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  // Floating White Garden Pulse Card (inside hero header)
                  GestureDetector(
                    onTap: () => Navigator.pushNamed(context, '/garden_main'),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.cardBg,
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: AppColors.softShadow,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    garden.stageName.toUpperCase(),
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                      color: AppColors.deepForest,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'GARDEN PULSE · STAGE ${garden.stageIndex} OF 3',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.8,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: AppColors.sageGreen,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${(garden.progress * 100).toInt()}% READY',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.3,
                                    color: AppColors.deepForest,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'GROWTH',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.9,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              Text(
                                'STAGE 3 THRIVING',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.6,
                                  color: AppColors.deepForest,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: garden.progress,
                              minHeight: 10,
                              backgroundColor: AppColors.sageGreen,
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                  AppColors.deepForest),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [

              // Mood Selector
              Text(
                'How are you feeling?',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: MoodType.values.map((mood) {
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3.0),
                      child: InkWell(
                        onTap: () {
                          Navigator.pushNamed(
                            context,
                            '/mood_checkin',
                            arguments: mood,
                          );
                        },
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: AppColors.cardBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Column(
                            children: [
                              Text(mood.emoji,
                                  style: const TextStyle(fontSize: 22)),
                              const SizedBox(height: 6),
                              Text(
                                mood.label,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),

              const SizedBox(height: 20),

              // Garden Card (Sage Green highlight)
              GestureDetector(
                onTap: () => Navigator.pushNamed(context, '/garden_main'),
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppColors.sageGreen,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.mutedGreen.withValues(alpha: 0.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Your garden',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.deepForest,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${garden.stageName} · ${(garden.progress * 100).toInt()}%',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.eco_outlined,
                              color: AppColors.deepForest,
                              size: 22,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: garden.progress,
                          minHeight: 8,
                          backgroundColor: Colors.white,
                          valueColor: const AlwaysStoppedAnimation<Color>(
                              AppColors.deepForest),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 22),

              // This Week Mood Row
              SectionHeader(
                title: 'This week',
                trailing: GestureDetector(
                  onTap: () => Navigator.pushNamed(context, '/mood_calendar'),
                  child: const Text(
                    'View history',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.deepForest,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _buildWeekDayRow(state),

              const SizedBox(height: 22),

              // Suggested For You
              Text(
                'Suggested for you',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              InkWell(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) =>
                          ActivityDetailsScreen(activity: suggested),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.cardBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.dustyBlue,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(suggested.icon,
                            color: AppColors.deepForest, size: 22),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              suggested.title,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${suggested.durationMinutes} min · Take a short pause',
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded,
                          color: AppColors.textSecondary),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 22),

              // Latest Journal
              Text(
                'Latest journal',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              if (latestJournal != null)
                InkWell(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) =>
                            JournalDetailsScreen(entry: latestJournal),
                      ),
                    );
                  },
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.cardBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          latestJournal.title,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          latestJournal.reflection,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                InkWell(
                  onTap: () => Navigator.pushNamed(context, '/add_journal'),
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.cardBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'No journal entries yet. Tap + to write one.',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        Icon(Icons.add_rounded, color: AppColors.deepForest),
                      ],
                    ),
                  ),
                ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWeekDayRow(AppDataState state) {
    final now = DateTime.now();
    final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
    final dayLabels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: List.generate(7, (i) {
        final dayDate = DateTime(monday.year, monday.month, monday.day + i);
        final isToday = dayDate.day == now.day &&
            dayDate.month == now.month &&
            dayDate.year == now.year;
        final matches = state.moodEntries.where((e) =>
            e.timestamp.day == dayDate.day &&
            e.timestamp.month == dayDate.month &&
            e.timestamp.year == dayDate.year);
        final mood = matches.isNotEmpty ? matches.first.mood : null;
        return _weekDayPill(dayLabels[i], mood, isToday);
      }),
    );
  }

  Widget _weekDayPill(String day, MoodType? mood, bool isSelected) {
    return Container(
      width: 44,
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: isSelected ? AppColors.sageGreen : AppColors.cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isSelected ? AppColors.deepForest : AppColors.border,
          width: isSelected ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        children: [
          Text(
            day,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          mood != null
              ? Text(mood.emoji, style: const TextStyle(fontSize: 14))
              : const SizedBox(height: 14),
        ],
      ),
    );
  }
}

// ============================================================================
// SCREEN 05: MOOD CHECK-IN SCREEN
// ============================================================================
class MoodCheckInScreen extends StatefulWidget {
  final MoodType? initialMood;
  final MoodEntry? entryToEdit;
  final DateTime? date;

  const MoodCheckInScreen(
      {super.key, this.initialMood, this.entryToEdit, this.date});

  @override
  State<MoodCheckInScreen> createState() => _MoodCheckInScreenState();
}

class _MoodCheckInScreenState extends State<MoodCheckInScreen> {
  late MoodType _selectedMood;
  late TextEditingController _noteController;
  bool _argsRead = false;

  DateTime get _entryDate =>
      widget.entryToEdit?.timestamp ?? widget.date ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _selectedMood =
        widget.entryToEdit?.mood ?? widget.initialMood ?? MoodType.calm;
    _noteController =
        TextEditingController(text: widget.entryToEdit?.note ?? '');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_argsRead) return;
    _argsRead = true;
    final args = ModalRoute.of(context)?.settings.arguments as MoodType?;
    if (args != null &&
        widget.initialMood == null &&
        widget.entryToEdit == null) {
      _selectedMood = args;
    }
  }

  void _saveCheckIn() {
    final state = AppStateProvider.of(context);
    if (widget.entryToEdit != null) {
      state.editMoodEntry(
          widget.entryToEdit!.id, _selectedMood, _noteController.text.trim());
    } else {
      final now = DateTime.now();
      final d = widget.date ?? now;
      state.addMoodEntry(_selectedMood, _noteController.text.trim(),
          date:
              DateTime(d.year, d.month, d.day, now.hour, now.minute, now.second));
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Mood check-in saved · +2% Garden Growth'),
        duration: Duration(seconds: 2),
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Mood check-in',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                fmtFullDate(_entryDate).toUpperCase(),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'How are you feeling?',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.deepForest,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Choose the mood that fits best right now.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
              ),
              const SizedBox(height: 24),

              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: MoodType.values.map((mood) {
                  final isSelected = _selectedMood == mood;
                  return InkWell(
                    onTap: () => setState(() => _selectedMood = mood),
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: 98,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      decoration: BoxDecoration(
                        color: isSelected ? AppColors.sageGreen : AppColors.cardBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isSelected
                              ? AppColors.deepForest
                              : AppColors.border,
                          width: isSelected ? 1.8 : 1.0,
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(mood.emoji,
                              style: const TextStyle(fontSize: 26)),
                          const SizedBox(height: 6),
                          Text(
                            mood.label,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),

              const SizedBox(height: 28),
              Text(
                'Note (optional)',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _noteController,
                maxLines: 5,
                decoration: const InputDecoration(
                  hintText: "What's on your mind?",
                  contentPadding: EdgeInsets.all(16),
                ),
              ),

              const SizedBox(height: 36),
              PrimaryButton(
                label: 'Save check-in',
                onPressed: _saveCheckIn,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// SCREEN 06: MOOD HISTORY SCREEN
// ============================================================================
class MoodHistoryScreen extends StatelessWidget {
  const MoodHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateProvider.of(context);
    final entries = state.moodEntries;

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        title: Text(
          'Mood History',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.calendar_month_outlined),
            onPressed: () => Navigator.pushNamed(context, '/mood_calendar'),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            children: [
              PrimaryButton(
                label: 'New check-in',
                icon: Icons.add_rounded,
                onPressed: () => Navigator.pushNamed(context, '/mood_checkin'),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Recent check-ins',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.sageGreen,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'RECENT',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: AppColors.deepForest,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                child: entries.isEmpty
                    ? const Center(
                        child: Text(
                          'No mood check-ins recorded yet.\nTap New check-in above to get started.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      )
                    : ListView.builder(
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          final item = entries[index];
                          final formattedDate =
                              '${fmtShort(item.timestamp)} ${item.timestamp.year} · ${fmtTime(item.timestamp)}';

                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            child: InkWell(
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => DailyDetailsScreen(
                                        date: item.timestamp),
                                  ),
                                );
                              },
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: AppColors.cardBg,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: item.mood.color,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Text(item.mood.emoji,
                                          style:
                                              const TextStyle(fontSize: 20)),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            formattedDate,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 14,
                                              color: AppColors.textPrimary,
                                            ),
                                          ),
                                          if (item.note.isNotEmpty) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              item.note,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 13,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const Icon(Icons.chevron_right_rounded,
                                        color: AppColors.textSecondary),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// SCREEN 07: MOOD CALENDAR SCREEN
// ============================================================================
class MoodCalendarScreen extends StatefulWidget {
  const MoodCalendarScreen({super.key});

  @override
  State<MoodCalendarScreen> createState() => _MoodCalendarScreenState();
}

class _MoodCalendarScreenState extends State<MoodCalendarScreen> {
  int _selectedDay = DateTime.now().day;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  void _changeMonth(int delta) => setState(() {
        _month = DateTime(_month.year, _month.month + delta);
        _selectedDay = 1;
      });

  @override
  Widget build(BuildContext context) {
    final state = AppStateProvider.of(context);
    final now = DateTime.now();
    final offset = _month.weekday - 1;
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;

    MoodType? getMoodForDay(int day) {
      final matches = state.moodEntries.where((e) =>
          e.timestamp.day == day &&
          e.timestamp.month == _month.month &&
          e.timestamp.year == _month.year);
      return matches.isNotEmpty ? matches.first.mood : null;
    }

    final selectedMood = getMoodForDay(_selectedDay);

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Calendar',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left_rounded),
                    onPressed: () => _changeMonth(-1),
                  ),
                  Text(
                    '${kMonths[_month.month - 1]} ${_month.year}',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right_rounded),
                    onPressed: () => _changeMonth(1),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']
                          .map((d) => SizedBox(
                                width: 36,
                                child: Text(
                                  d,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 12),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 7,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 6,
                      ),
                      itemCount: ((offset + daysInMonth) / 7).ceil() * 7,
                      itemBuilder: (context, index) {
                        final dayNum = index - offset + 1;
                        if (dayNum < 1 || dayNum > daysInMonth) {
                          final other =
                              DateTime(_month.year, _month.month, dayNum);
                          return _dayCell('${other.day}', false, null, false);
                        }

                        MoodType? dayMood = getMoodForDay(dayNum);
                        bool isToday = sameDay(
                            DateTime(_month.year, _month.month, dayNum), now);
                        bool isSelected = _selectedDay == dayNum;

                        return InkWell(
                          onTap: () {
                            setState(() => _selectedDay = dayNum);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => DailyDetailsScreen(
                                  date: DateTime(
                                      _month.year, _month.month, dayNum),
                                ),
                              ),
                            );
                          },
                          child: _dayCell(
                              '$dayNum', isToday, dayMood, isSelected),
                        );
                      },
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Selected · ${fmtShort(DateTime(_month.year, _month.month, _selectedDay))}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Outlined day = today. An icon marks a check-in.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: selectedMood != null
                            ? selectedMood.color
                            : AppColors.warmCream,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        selectedMood != null ? selectedMood.label : 'No log',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          color: AppColors.deepForest,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              PrimaryButton(
                label: 'View monthly summary',
                onPressed: () => Navigator.pushNamed(
                  context,
                  '/monthly_summary',
                  arguments: _month,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dayCell(
      String text, bool isToday, MoodType? mood, bool isSelected) {
    return Container(
      decoration: BoxDecoration(
        color: isSelected
            ? AppColors.sageGreen
            : (isToday ? AppColors.cardBg : Colors.transparent),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isToday ? AppColors.deepForest : Colors.transparent,
          width: 1.5,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
              color: AppColors.textPrimary,
            ),
          ),
          if (mood != null) ...[
            const SizedBox(height: 1),
            Text(mood.emoji, style: const TextStyle(fontSize: 11)),
          ],
        ],
      ),
    );
  }
}

// ============================================================================
// SCREEN 08: DAILY DETAILS SCREEN
// ============================================================================
class DailyDetailsScreen extends StatelessWidget {
  final DateTime date;

  const DailyDetailsScreen({super.key, required this.date});

  @override
  Widget build(BuildContext context) {
    final state = AppStateProvider.of(context);
    final moodMatches = state.moodEntries.where(
      (e) =>
          e.timestamp.day == date.day &&
          e.timestamp.month == date.month &&
          e.timestamp.year == date.year,
    );

    final journalEntriesForDay = state.journalEntries
        .where((j) => sameDay(j.timestamp, date))
        .toList();

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Daily details',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                fmtFullDate(date).toUpperCase(),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 14),

              if (moodMatches.isNotEmpty)
                for (final moodEntry in moodMatches)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppColors.cardBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: moodEntry.mood.color,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                children: [
                                  Text(moodEntry.mood.emoji,
                                      style: const TextStyle(fontSize: 22)),
                                  const SizedBox(height: 2),
                                  Text(
                                    moodEntry.mood.label,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 14),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  moodEntry.mood.label,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Mood check-in · ${fmtTime(moodEntry.timestamp)}',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          moodEntry.note.isNotEmpty
                              ? moodEntry.note
                              : 'No note added for this check-in.',
                          style: const TextStyle(
                              fontSize: 14, color: AppColors.textPrimary),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(double.infinity, 44),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  side: const BorderSide(color: AppColors.border),
                                ),
                                onPressed: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => MoodCheckInScreen(
                                          entryToEdit: moodEntry),
                                    ),
                                  );
                                },
                                child: const Text(
                                  'Edit',
                                  style: TextStyle(
                                    color: AppColors.deepForest,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(double.infinity, 44),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  side: const BorderSide(color: AppColors.border),
                                ),
                                onPressed: () {
                                  state.deleteMoodEntry(moodEntry.id);
                                  Navigator.pop(context);
                                },
                                child: const Text(
                                  'Delete',
                                  style: TextStyle(
                                    color: AppColors.errorText,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
              else
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppColors.cardBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    children: [
                      const Text(
                        'No mood check-in recorded for this date.',
                        style: TextStyle(
                            fontSize: 14, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      if (!date.isAfter(DateTime.now()))
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            side: const BorderSide(color: AppColors.border),
                          ),
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) =>
                                  MoodCheckInScreen(date: date),
                            ),
                          ),
                          child: const Text(
                            '+ Add check-in',
                            style: TextStyle(
                              color: AppColors.deepForest,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

              const SizedBox(height: 24),
              Text(
                'Journal entries',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 12),

              if (journalEntriesForDay.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.cardBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: const Text(
                    'No journal entries written on this day.',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                )
              else
                ...journalEntriesForDay.map((journal) {
                  return InkWell(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) =>
                              JournalDetailsScreen(entry: journal),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: AppColors.cardBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  journal.title,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${fmtShort(journal.timestamp)} · Reflection',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded,
                              color: AppColors.textSecondary),
                        ],
                      ),
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// SCREEN 09: MONTHLY SUMMARY SCREEN
// ============================================================================
class MonthlySummaryScreen extends StatelessWidget {
  const MonthlySummaryScreen({super.key});

  String _calculateMostFrequent(List<MoodEntry> entries) {
    if (entries.isEmpty) return 'None yet';
    Map<MoodType, int> counts = {for (var m in MoodType.values) m: 0};
    for (var e in entries) {
      counts[e.mood] = (counts[e.mood] ?? 0) + 1;
    }
    var sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sorted.first.key.label;
  }

  Map<MoodType, double> _calculateBreakdown(List<MoodEntry> entries) {
    if (entries.isEmpty) return {for (var m in MoodType.values) m: 0.0};
    Map<MoodType, int> counts = {for (var m in MoodType.values) m: 0};
    for (var e in entries) {
      counts[e.mood] = (counts[e.mood] ?? 0) + 1;
    }
    return counts.map((k, v) => MapEntry(k, v / entries.length));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateProvider.of(context);
    final month = ModalRoute.of(context)?.settings.arguments as DateTime? ??
        DateTime.now();
    bool inMonth(DateTime d) => d.year == month.year && d.month == month.month;
    final moods =
        state.moodEntries.where((e) => inMonth(e.timestamp)).toList();
    final journalCount =
        state.journalEntries.where((j) => inMonth(j.timestamp)).length;
    final breakdown = _calculateBreakdown(moods);
    final mostFrequent = _calculateMostFrequent(moods);

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Monthly summary',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${kMonths[month.month - 1]} ${month.year}',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.deepForest,
                ),
              ),
              const SizedBox(height: 16),

              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.4,
                children: [
                  _statCard('Total check-ins', '${moods.length}',
                      Icons.check_circle_outline_rounded, AppColors.sageGreen),
                  _statCard('Most frequent', mostFrequent,
                      Icons.spa_outlined, AppColors.dustyBlue),
                  _statCard('Journal entries', '$journalCount',
                      Icons.menu_book_outlined, AppColors.softLavender),
                  _statCard('Activities done',
                      '${state.completedActivitiesCount}',
                      Icons.eco_outlined, AppColors.sageGreen),
                ],
              ),

              const SizedBox(height: 24),
              Text(
                'Mood breakdown',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 14),

              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    _barRow('Calm', breakdown[MoodType.calm] ?? 0.0,
                        const Color(0xFF9EB5C7)),
                    _barRow('Happy', breakdown[MoodType.happy] ?? 0.0,
                        AppColors.mutedGreen),
                    _barRow('Anxious', breakdown[MoodType.anxious] ?? 0.0,
                        AppColors.deepForest.withValues(alpha: 0.7)),
                    _barRow('Tired', breakdown[MoodType.tired] ?? 0.0,
                        const Color(0xFFC4C0B3)),
                    _barRow('Sad', breakdown[MoodType.sad] ?? 0.0,
                        const Color(0xFFB5AAC9)),
                  ],
                ),
              ),

              const SizedBox(height: 24),
              Text(
                'Monthly reflection',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.sageGreen,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.mutedGreen.withValues(alpha: 0.5)),
                ),
                child: Text(
                  moods.isEmpty
                      ? 'Start logging your daily mood and reflections to see monthly insights here.'
                      : 'You recorded $mostFrequent as your top mood this month. Keep building steady self-care habits for a balanced mind.',
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: AppColors.deepForest,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statCard(String label, String val, IconData icon, Color tint) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  val,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppColors.deepForest,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: tint,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: AppColors.deepForest, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _barRow(String label, double pct, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7.0),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: pct,
                minHeight: 10,
                backgroundColor: AppColors.warmCream,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 34,
            child: Text(
              '${(pct * 100).toInt()}%',
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// SCREEN 10: JOURNAL LIST SCREEN
// ============================================================================
class JournalListScreen extends StatelessWidget {
  const JournalListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateProvider.of(context);
    final entries = state.journalEntries;

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        title: Text(
          'Journal',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_rounded),
            onPressed: () => Navigator.pushNamed(context, '/add_journal'),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'A private space for thoughts and daily reflections.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
              ),
              const SizedBox(height: 18),
              Expanded(
                child: entries.isEmpty
                    ? const Center(
                        child: Text(
                          'No journal entries written yet.\nTap + to write your first reflection.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      )
                    : ListView.builder(
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          final item = entries[index];
                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            child: InkWell(
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) =>
                                        JournalDetailsScreen(entry: item),
                                  ),
                                );
                              },
                              borderRadius: BorderRadius.circular(18),
                              child: Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: AppColors.cardBg,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            item.title,
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.textPrimary,
                                            ),
                                          ),
                                        ),
                                        if (item.mood != null)
                                          Text(item.mood!.emoji,
                                              style: const TextStyle(
                                                  fontSize: 16)),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      fmtDate(item.timestamp),
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      item.reflection,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: AppColors.deepForest,
        foregroundColor: Colors.white,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: const Icon(Icons.add_rounded),
        onPressed: () => Navigator.pushNamed(context, '/add_journal'),
      ),
    );
  }
}

// ============================================================================
// SCREEN 11: ADD / EDIT JOURNAL SCREEN
// ============================================================================
class AddEditJournalScreen extends StatefulWidget {
  final JournalEntry? entryToEdit;

  const AddEditJournalScreen({super.key, this.entryToEdit});

  @override
  State<AddEditJournalScreen> createState() => _AddEditJournalScreenState();
}

class _AddEditJournalScreenState extends State<AddEditJournalScreen> {
  late TextEditingController _titleController;
  late TextEditingController _reflectionController;
  MoodType? _selectedMood;
  Uint8List? _photo;

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final file = await ImagePicker().pickImage(
          source: source, maxWidth: 1024, maxHeight: 1024, imageQuality: 60);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.length > 700 * 1024) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('That photo is too large. Please choose another.')));
        return;
      }
      setState(() => _photo = bytes);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Could not open the camera or gallery.')));
    }
  }

  @override
  void initState() {
    super.initState();
    _titleController =
        TextEditingController(text: widget.entryToEdit?.title ?? '');
    _reflectionController =
        TextEditingController(text: widget.entryToEdit?.reflection ?? '');
    _selectedMood = widget.entryToEdit?.mood;
    _photo = widget.entryToEdit?.photo;
  }

  void _saveEntry() {
    final title = _titleController.text.trim();
    final reflection = _reflectionController.text.trim();

    if (title.isEmpty || reflection.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add a title and reflection.')),
      );
      return;
    }

    final state = AppStateProvider.of(context);
    if (widget.entryToEdit != null) {
      state.editJournalEntry(
          widget.entryToEdit!.id, title, reflection, _selectedMood, _photo);
    } else {
      state.addJournalEntry(title, reflection,
          mood: _selectedMood, photo: _photo);
    }

    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.entryToEdit == null ? 'New entry' : 'Edit entry',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Title',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 6),
              TextField(
                controller: _titleController,
                decoration: const InputDecoration(hintText: 'e.g. A quiet walk'),
              ),
              const SizedBox(height: 18),
              const Text('Reflection',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 6),
              TextField(
                controller: _reflectionController,
                maxLines: 6,
                decoration:
                    const InputDecoration(hintText: 'Write your thoughts...'),
              ),
              const SizedBox(height: 18),

              const Text('Mood tag (optional)',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: MoodType.values.map((mood) {
                  final isSelected = _selectedMood == mood;
                  return InkWell(
                    onTap: () => setState(() => _selectedMood = mood),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isSelected ? AppColors.sageGreen : AppColors.cardBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isSelected
                              ? AppColors.deepForest
                              : AppColors.border,
                        ),
                      ),
                      child: Text(mood.emoji,
                          style: const TextStyle(fontSize: 20)),
                    ),
                  );
                }).toList(),
              ),

              const SizedBox(height: 20),

              if (_photo != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.memory(_photo!,
                      height: 160, width: double.infinity, fit: BoxFit.cover),
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _photo = null),
                  icon: const Icon(Icons.delete_outline, color: AppColors.errorText),
                  label: const Text('Remove photo',
                      style: TextStyle(color: AppColors.errorText)),
                ),
                const SizedBox(height: 8),
              ],
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                  backgroundColor: AppColors.cardBg,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  side: const BorderSide(color: AppColors.border),
                ),
                onPressed: () => _pickPhoto(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined,
                    color: AppColors.deepForest),
                label: const Text('Upload Photo from Gallery',
                    style: TextStyle(
                        color: AppColors.deepForest,
                        fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                  backgroundColor: AppColors.cardBg,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  side: const BorderSide(color: AppColors.border),
                ),
                onPressed: () => _pickPhoto(ImageSource.camera),
                icon: const Icon(Icons.camera_alt_outlined,
                    color: AppColors.deepForest),
                label: const Text('Take Photo with Camera',
                    style: TextStyle(
                        color: AppColors.deepForest,
                        fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 32),
              PrimaryButton(
                label: 'Save entry',
                onPressed: _saveEntry,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// SCREEN 12: JOURNAL DETAILS SCREEN
// ============================================================================
class JournalDetailsScreen extends StatelessWidget {
  final JournalEntry entry;

  const JournalDetailsScreen({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    final state = AppStateProvider.of(context);
    final entry = state.journalEntries.firstWhere((e) => e.id == this.entry.id,
        orElse: () => this.entry);

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Journal entry',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      entry.title,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppColors.deepForest,
                      ),
                    ),
                  ),
                  if (entry.mood != null)
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: entry.mood!.color,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(entry.mood!.emoji,
                          style: const TextStyle(fontSize: 22)),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                fmtDate(entry.timestamp),
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 20),

              if (entry.photo != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.memory(entry.photo!,
                      width: double.infinity, fit: BoxFit.cover),
                ),
                const SizedBox(height: 16),
              ],

              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  entry.reflection,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.6,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),

              const SizedBox(height: 28),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        side: const BorderSide(color: AppColors.border),
                      ),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) =>
                                AddEditJournalScreen(entryToEdit: entry),
                          ),
                        );
                      },
                      child: const Text(
                        'Edit',
                        style: TextStyle(
                          color: AppColors.deepForest,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        side: const BorderSide(color: AppColors.border),
                      ),
                      onPressed: () {
                        state.deleteJournalEntry(entry.id);
                        Navigator.pop(context);
                      },
                      child: const Text(
                        'Delete',
                        style: TextStyle(
                          color: AppColors.errorText,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// SCREEN 13: SELF-CARE ACTIVITIES SCREEN
// ============================================================================
class SelfCareScreen extends StatelessWidget {
  const SelfCareScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateProvider.of(context);
    final garden = state.garden;

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        title: Text(
          'Self-care',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Garden Card Banner
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.sageGreen,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.mutedGreen.withValues(alpha: 0.5)),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Your garden',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.deepForest,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${garden.stageName} · ${(garden.progress * 100).toInt()}%',
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.eco_outlined,
                            color: AppColors.deepForest,
                            size: 22,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.deepForest,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () =>
                            Navigator.pushNamed(context, '/garden_main'),
                        child: const Text(
                          'Open garden',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),
              Text(
                'Self-care activities',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              const Text(
                'Pick a short break that fits your day.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 16),

              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.2,
                ),
                itemCount: state.activities.length,
                itemBuilder: (context, index) {
                  final act = state.activities[index];
                  final accentBg = index % 3 == 0
                      ? AppColors.sageGreen
                      : (index % 3 == 1
                          ? AppColors.dustyBlue
                          : AppColors.softLavender);

                  return InkWell(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) =>
                              ActivityDetailsScreen(activity: act),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.cardBg,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: accentBg,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(act.icon,
                                    size: 20, color: AppColors.deepForest),
                              ),
                              if (act.isCompleted)
                                const Icon(Icons.check_circle_rounded,
                                    size: 20, color: AppColors.deepForest),
                            ],
                          ),
                          const Spacer(),
                          Text(
                            act.title,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${act.durationMinutes} min',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// SCREEN 14: ACTIVITY DETAILS SCREEN
// ============================================================================
class ActivityDetailsScreen extends StatelessWidget {
  final SelfCareActivity activity;

  const ActivityDetailsScreen({super.key, required this.activity});

  @override
  Widget build(BuildContext context) {
    final state = AppStateProvider.of(context);

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.sageGreen,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(activity.icon,
                          size: 30, color: AppColors.deepForest),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      activity.title,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppColors.deepForest,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      activity.description,
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.dustyBlue,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${activity.durationMinutes} MIN · ${activity.tag}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: AppColors.deepForest,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),
              Text(
                'How to do it',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 12),

              ...activity.steps.map((stepText) {
                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.cardBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          stepText,
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.45,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded,
                          color: AppColors.textSecondary),
                    ],
                  ),
                );
              }),

              const SizedBox(height: 28),
              PrimaryButton(
                label: activity.isCompleted ? 'Completed' : 'Mark complete',
                icon: activity.isCompleted ? Icons.check_rounded : null,
                backgroundColor: activity.isCompleted
                    ? AppColors.mutedGreen
                    : AppColors.deepForest,
                textColor:
                    activity.isCompleted ? AppColors.deepForest : Colors.white,
                onPressed: () {
                  state.markActivityComplete(activity.id);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Activity completed · +5% Garden Growth'),
                    ),
                  );
                  Navigator.pop(context);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// SCREEN 15: GARDEN MAIN SCREEN
// ============================================================================
class GardenMainScreen extends StatelessWidget {
  const GardenMainScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateProvider.of(context);
    final garden = state.garden;

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'My garden',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Steady growth every day',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.deepForest,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Check in and take time for yourself as you tend your plant.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
              ),
              const SizedBox(height: 20),

              Container(
                width: double.infinity,
                height: 240,
                decoration: BoxDecoration(
                  color: AppColors.cardBg,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppColors.border),
                ),
                child: Center(
                  child: PlantWidget(progress: garden.progress, size: 165),
                ),
              ),

              const SizedBox(height: 20),

              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          garden.stageName,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          '${(garden.progress * 100).toInt()}%',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.deepForest,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: garden.progress,
                        minHeight: 8,
                        backgroundColor: AppColors.sageGreen,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                            AppColors.deepForest),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      garden.nextStageText,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 32),
              PrimaryButton(
                label: 'Start gardening',
                onPressed: () =>
                    Navigator.pushNamed(context, '/garden_gameplay'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// SCREEN 16: GARDEN GAMEPLAY SCREEN
// ============================================================================
class GardenGameplayScreen extends StatefulWidget {
  const GardenGameplayScreen({super.key});

  @override
  State<GardenGameplayScreen> createState() => _GardenGameplayScreenState();
}

class _GardenGameplayScreenState extends State<GardenGameplayScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 1.08).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOut),
    );
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  void _triggerCareAction(String actionName, VoidCallback action) {
    _animController.forward().then((_) => _animController.reverse());
    action();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$actionName complete · +5% Growth'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateProvider.of(context);
    final garden = state.garden;

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Garden',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ScaleTransition(
                scale: _scaleAnimation,
                child: Container(
                  width: double.infinity,
                  height: 225,
                  decoration: BoxDecoration(
                    color: AppColors.cardBg,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Center(
                    child: PlantWidget(progress: garden.progress, size: 155),
                  ),
                ),
              ),

              const SizedBox(height: 20),

              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          garden.stageName,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          '${(garden.progress * 100).toInt()}%',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.deepForest,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: garden.progress,
                        minHeight: 8,
                        backgroundColor: AppColors.sageGreen,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                            AppColors.deepForest),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Give your plant water and sunlight to help it grow.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => _triggerCareAction(
                          'Watering', () => state.waterPlant()),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.dustyBlue,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: AppColors.deepForest.withValues(alpha: 0.12)),
                        ),
                        child: const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.water_drop_outlined,
                                color: AppColors.deepForest, size: 28),
                            SizedBox(height: 10),
                            Text(
                              'Water',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.deepForest,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Hydrate your plant',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: InkWell(
                      onTap: () => _triggerCareAction(
                          'Sunlight', () => state.sunlightPlant()),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.sageGreen,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: AppColors.deepForest.withValues(alpha: 0.12)),
                        ),
                        child: const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.wb_sunny_outlined,
                                color: AppColors.deepForest, size: 28),
                            SizedBox(height: 10),
                            Text(
                              'Sunlight',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.deepForest,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Provide natural light',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 24),
              const Center(
                child: Text(
                  'Care actions help your plant reach its next stage.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// SCREEN 17: PROFILE SCREEN WITH FIREBASE AUTH LOGOUT
// ============================================================================
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateProvider.of(context);
    final user = state.user;

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        title: Text(
          'Profile',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // User Card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: AppColors.sageGreen,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.mutedGreen),
                      ),
                      child: const Center(
                        child: Icon(Icons.person_outline_rounded,
                            size: 28, color: AppColors.deepForest),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.name.isNotEmpty ? user.name : 'User',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              color: AppColors.deepForest,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            user.email.isNotEmpty
                                ? user.email
                                : 'No email logged in',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              Row(
                children: [
                  _profileStat('${state.moodEntries.length}', 'Mood logs'),
                  const SizedBox(width: 10),
                  _profileStat('${state.journalEntries.length}', 'Entries'),
                  const SizedBox(width: 10),
                  _profileStat('${state.completedActivitiesCount}', 'Activities'),
                ],
              ),

              const SizedBox(height: 24),
              Text(
                'Preferences',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 12),

              _preferenceTile(
                title: 'Edit name',
                subtitle: user.name.isNotEmpty ? user.name : 'Set name',
                onTap: () => _showEditNameDialog(context, state, user.name),
              ),
              const SizedBox(height: 10),

              _preferenceTile(
                title: 'Daily reminder',
                subtitle: user.dailyReminder
                    ? 'On · ${user.reminderTime}'
                    : 'Off',
                onTap: () => _showReminderDialog(
                    context, state, user.dailyReminder, user.reminderTime),
              ),
              const SizedBox(height: 10),

              _preferenceTile(
                title: 'Reset progress',
                subtitle: 'Manage your garden progress',
                onTap: () => _showResetConfirmation(context, state),
              ),

              const SizedBox(height: 32),

              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50),
                  backgroundColor: AppColors.cardBg,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  side: const BorderSide(color: AppColors.border),
                ),
                onPressed: () async {
                  await state.logout();
                  if (context.mounted) {
                    Navigator.pushNamedAndRemoveUntil(
                        context, '/login', (route) => false);
                  }
                },
                child: const Text(
                  'Log out',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.deepForest,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _profileStat(String count, String label) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: AppColors.cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          children: [
            Text(
              count,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.deepForest,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _preferenceTile({
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            const Icon(Icons.chevron_right_rounded,
                color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }

  void _showEditNameDialog(
      BuildContext context, AppDataState state, String currentName) {
    final controller = TextEditingController(text: currentName);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Edit Name',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel',
                style: TextStyle(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () {
              state.updateName(controller.text.trim());
              Navigator.pop(context);
            },
            child: const Text('Save',
                style: TextStyle(
                    color: AppColors.deepForest, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  void _showReminderDialog(BuildContext context, AppDataState state,
      bool currentVal, String currentTime) {
    bool enabled = currentVal;
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            'Daily Reminder',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                activeThumbColor: AppColors.deepForest,
                title: const Text('Enable Reminder'),
                value: enabled,
                onChanged: (val) => setDialogState(() => enabled = val),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel',
                  style: TextStyle(color: AppColors.textSecondary)),
            ),
            TextButton(
              onPressed: () {
                state.updateReminder(enabled, currentTime);
                Navigator.pop(context);
              },
              child: const Text('Save',
                  style: TextStyle(
                      color: AppColors.deepForest,
                      fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  void _showResetConfirmation(BuildContext context, AppDataState state) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Reset Progress?',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
        content: const Text(
          'This will reset your garden progress and check-in stats back to default. This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel',
                style: TextStyle(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () {
              state.resetProgress();
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('App progress has been reset.')),
              );
            },
            child: const Text('Reset',
                style: TextStyle(
                    color: AppColors.errorText, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}
