import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:async';
import 'package:url_launcher/url_launcher.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
late final FirebaseApp adminFirebaseApp;
late final FirebaseAuth adminAuth;
late final FirebaseFirestore adminFirestore;
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(
  RemoteMessage message,
) async {
  await Firebase.initializeApp();
}

final GlobalKey<NavigatorState> navigatorKey =
    GlobalKey<NavigatorState>();

final FlutterLocalNotificationsPlugin localNotifications =
    FlutterLocalNotificationsPlugin();

Future<void> initializeLocalNotifications() async {
  const androidSettings =
      AndroidInitializationSettings('@mipmap/ic_launcher');

  const initializationSettings = InitializationSettings(
    android: androidSettings,
  );

  await localNotifications.initialize(
    settings: initializationSettings,
  );

  const channel = AndroidNotificationChannel(
    'orders_channel',
    'Order Notifications',
    description: 'New vegetable orders',
    importance: Importance.max,
  );

  final androidPlugin = localNotifications
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  await androidPlugin?.createNotificationChannel(channel);
  await androidPlugin?.requestNotificationsPermission();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp();

  await initializeLocalNotifications();

  adminFirebaseApp = await Firebase.initializeApp(
    name: 'adminApp',
    options: Firebase.app().options,
  );

  adminAuth = FirebaseAuth.instanceFor(
    app: adminFirebaseApp,
  );

  adminFirestore = FirebaseFirestore.instanceFor(
    app: adminFirebaseApp,
  );

  await FirebaseMessaging.instance.requestPermission();

  FirebaseMessaging.onBackgroundMessage(
    firebaseMessagingBackgroundHandler,
  );

  FirebaseMessaging.onMessage.listen(
    (RemoteMessage message) async {
      final title = message.notification?.title ??
          'નવો ઓર્ડર આવ્યો છે';

      final body = message.notification?.body ??
          'Admin પેનલમાં નવો ઓર્ડર આવ્યો છે.';

      await localNotifications.show(
        id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'orders_channel',
            'Order Notifications',
            channelDescription: 'New vegetable orders',
            importance: Importance.max,
            priority: Priority.high,
          ),
        ),
        payload: message.data['orderId']?.toString(),
      );
    },
  );

  FirebaseMessaging.onMessageOpenedApp.listen(
    (RemoteMessage message) {
      final orderId = message.data['orderId'];

      if (orderId != null) {
        navigatorKey.currentState?.push(
          MaterialPageRoute(
            builder: (_) => OrderDetailsPage(
              orderId: orderId,
            ),
          ),
        );
      }
    },
  );

  final initialMessage =
      await FirebaseMessaging.instance.getInitialMessage();

  if (initialMessage != null) {
    final orderId = initialMessage.data['orderId'];

    if (orderId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        navigatorKey.currentState?.push(
          MaterialPageRoute(
            builder: (_) => OrderDetailsPage(
              orderId: orderId,
            ),
          ),
        );
      });
    }
  }

  runApp(const MaaChamundaApp());
}

Future<void> saveAdminFcmToken() async {
  final token = await FirebaseMessaging.instance.getToken();

  if (token == null) return;

  await adminFirestore.collection('adminDevices').doc(token).set({
    'token': token,
    'createdAt': FieldValue.serverTimestamp(),
  });
}

void listenForAdminTokenRefresh() {
  FirebaseMessaging.instance.onTokenRefresh.listen(
    (newToken) async {
      await adminFirestore
          .collection('adminDevices')
          .doc(newToken)
          .set({
        'token': newToken,
        'createdAt': FieldValue.serverTimestamp(),
      });
    },
  );
}

Future<XFile?> pickVegetableImage() async {
  final picker = ImagePicker();

  return await picker.pickImage(
    source: ImageSource.gallery,
    imageQuality: 80,
  );
}

Future<String?> uploadVegetableImage(XFile image) async {
  final url = Uri.parse(
    'https://api.cloudinary.com/v1_1/ezcp46fg/image/upload',
  );

  final request = http.MultipartRequest('POST', url);

  request.fields['upload_preset'] = 'maa_chamunda_upload';

  request.files.add(
    await http.MultipartFile.fromPath('file', image.path),
  );

  final response = await request.send();
  final responseData = await response.stream.bytesToString();

  if (response.statusCode == 200) {
    final data = jsonDecode(responseData);
    return data['secure_url'];
  }

  throw Exception('ફોટો અપલોડ થયો નથી: $responseData');
}
        

class CustomerLoginPage extends StatefulWidget {
  const CustomerLoginPage({super.key});

  @override
  State<CustomerLoginPage> createState() =>
      _CustomerLoginPageState();
}

class _CustomerLoginPageState
    extends State<CustomerLoginPage> {
  final phoneController = TextEditingController();
  final otpController = TextEditingController();

  String? verificationId;
  bool loading = false;
  String message = '';

  Future<void> sendOtp() async {
    final number = phoneController.text.trim();

    if (!RegExp(r'^[0-9]{10}$').hasMatch(number)) {
      setState(() {
        message = 'યોગ્ય 10 અંકનો મોબાઇલ નંબર લખો.';
      });
      return;
    }

    setState(() {
      loading = true;
      message = '';
    });

    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: '+91$number',

        verificationCompleted: (credential) async {
          await signIn(credential);
        },

        verificationFailed: (e) {
          if (!mounted) return;
          setState(() {
            loading = false;
            message = 'OTP મોકલવામાં ભૂલ: ${e.message}';
          });
        },

        codeSent: (id, token) {
          if (!mounted) return;
          setState(() {
            verificationId = id;
            loading = false;
            message = 'OTP મોકલાઈ ગયો. OTP લખો.';
          });
        },

        codeAutoRetrievalTimeout: (id) {
          verificationId = id;
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        message = 'ભૂલ: $e';
      });
    }
  }

  Future<void> verifyOtp() async {
    if (verificationId == null ||
        otpController.text.trim().isEmpty) {
      setState(() {
        message = 'OTP લખો.';
      });
      return;
    }

    setState(() {
      loading = true;
      message = '';
    });

    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: verificationId!,
        smsCode: otpController.text.trim(),
      );

      await signIn(credential);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        message = 'OTP ખોટો છે અથવા સમય પૂરો થયો છે.';
      });
    }
  }

  
Future<void> signIn(PhoneAuthCredential credential) async {
  final userCredential =
      await FirebaseAuth.instance.signInWithCredential(credential);

  final user = userCredential.user;

  if (user != null) {
    final token = await FirebaseMessaging.instance.getToken();

    if (token != null) {
      await FirebaseFirestore.instance
          .collection('customerDevices')
          .doc(user.uid)
          .set({
        'uid': user.uid,
        'phone': user.phoneNumber,
        'token': token,
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
  }

  if (!mounted) return;

  Navigator.pushReplacement(
    context,
    MaterialPageRoute(
      builder: (_) => const ShopHomePage(),
    ),
  );
}
  

  @override
  void dispose() {
    phoneController.dispose();
    otpController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Customer Login'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 35),
            const Icon(
              Icons.phone_android,
              size: 70,
              color: Colors.green,
            ),
            const SizedBox(height: 20),
            const Text(
              'મોબાઇલ OTPથી Login કરો',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 25),
            TextField(
              controller: phoneController,
              keyboardType: TextInputType.phone,
              maxLength: 10,
              decoration: const InputDecoration(
                labelText: 'મોબાઇલ નંબર (10 અંક)',
                prefixText: '+91 ',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            ElevatedButton(
              onPressed: loading ? null : sendOtp,
              child: const Text('OTP મોકલો'),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: otpController,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: const InputDecoration(
                labelText: 'OTP લખો',
                border: OutlineInputBorder(),
              ),
            ),
            ElevatedButton(
              onPressed: loading ? null : verifyOtp,
              child: const Text('OTP ચકાસો અને Login કરો'),
            ),
            if (loading)
              const Center(
                child: CircularProgressIndicator(),
              ),
            if (message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class MaaChamundaApp extends StatelessWidget {
  const MaaChamundaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'Maa Chamunda Vegetable',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF16834A)),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF7FAF7),
      ),
      home: FirebaseAuth.instance.currentUser == null
    ? const CustomerLoginPage()
    : const ShopHomePage(),
    );
  }
}

class Vegetable {
  final String id;
  final String gu;
  final String hi;
  final String en;
  final String category;
  final String emoji;
  final int price250;
  final int price500;
  final int price1kg;
  final String imageUrl;

  const Vegetable(
    this.id,
    this.gu,
    this.hi,
    this.en,
    this.category,
    this.emoji,
    this.price250,
    this.price500,
    this.price1kg,
    this.imageUrl,
  );
}
class ShopHomePage extends StatefulWidget {
  const ShopHomePage({super.key});

  @override
  State<ShopHomePage> createState() => _ShopHomePageState();
}

class _ShopHomePageState extends State<ShopHomePage> {
  final Map<String, int> cart = {};
  final Map<String, String> selectedWeights = {};
  List<Vegetable> vegetables = [];
  bool loadingVegetables = true;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      vegetableSubscription;

  @override
  void initState() {
    super.initState();
    listenToVegetables();
  }

  @override
  void dispose() {
    vegetableSubscription?.cancel();
    super.dispose();
  }

  void listenToVegetables() {
    vegetableSubscription = FirebaseFirestore.instance
        .collection('vegetables')
        .where('available', isEqualTo: true)
        .snapshots()
        .listen(
      (snapshot) {
        final loaded = snapshot.docs.map((doc) {
          final data = doc.data();
          debugPrint('${data['gu']} => ${data['imageUrl']}');

          return Vegetable(
            doc.id,
            data['gu']?.toString() ?? '',
            data['hi']?.toString() ?? '',
            data['en']?.toString() ?? '',
            data['category']?.toString() ?? '',
            '🥬',
            (data['price250'] as num?)?.toInt() ?? 0,
            (data['price500'] as num?)?.toInt() ?? 0,
            (data['price1kg'] as num?)?.toInt() ?? 0,
            data['imageUrl']?.toString() ?? '',
          );
        }).toList();

        if (!mounted) return;

        setState(() {
          vegetables = loaded;
          loadingVegetables = false;
          categories = [
  'બધા',
  'પાંદડાવાળા શાક',
  'મૂળવાળા શાક',
  'કંદવાળા શાક',
  'ફળવાળા શાક',
  'ફૂલવાળા શાક',
  'મસાલાવાળા શાક',
  'અન્ય',
];
        });
      },
      onError: (error) {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('શાકભાજી લાવવામાં ભૂલ: $error')),
        );
      },
    );
  }
  String language = 'ગુજરાતી';
  int selectedTab = 0;
  String selectedCategory = 'બધા';
  String searchQuery = '';
List<String> categories = ['બધા'];

  String t(String gu, String hi, String en) {
    if (language == 'हिन्दी') return hi;
    if (language == 'English') return en;
    return gu;
  }

int get itemCount => cart.values.fold(0, (sum, qty) => sum + qty);

int priceFor(Vegetable p, String weight) {
  if (weight == '250g') return p.price250;
  if (weight == '500g') return p.price500;
  return p.price1kg;
}

int get subtotal => cart.entries.fold(
  0,
  (sum, entry) {
    final p = vegetables.firstWhere(
      (v) => v.id == entry.key.split('_').first,
    );
    final weight = entry.key.split('_').last;
    return sum + priceFor(p, weight) * entry.value;
  },
);
  
  void changeQty(Vegetable p, String weight, int delta) {
    setState(() {
      final key = '${p.id}_$weight';
final next = (cart[key] ?? 0) + delta;

if (next <= 0) {
  cart.remove(key);
} else {
  cart[key] = next;
}
   });
   }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF16834A),
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Maa Chamunda Vegetable',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
            Text('Fresh vegetables • Home delivery',
                style: TextStyle(fontSize: 11)),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Language',
            icon: const Icon(Icons.language),
            onSelected: (v) => setState(() => language = v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'ગુજરાતી', child: Text('ગુજરાતી')),
              PopupMenuItem(value: 'हिन्दी', child: Text('हिन्दी')),
              PopupMenuItem(value: 'English', child: Text('English')),
            ],
          ),
          IconButton(
            tooltip: 'Admin demo',
            icon: const Icon(Icons.admin_panel_settings_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AdminDemoPage()),
            ),
          ),
        ],
      ),
      body: selectedTab == 0 ? _buildHome() : _buildCart(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedTab,
        onDestinationSelected: (v) => setState(() => selectedTab = v),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.storefront_outlined),
            selectedIcon: const Icon(Icons.storefront),
            label: t('શોપ', 'दुकान', 'Shop'),
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: itemCount > 0,
              label: Text('$itemCount'),
              child: const Icon(Icons.shopping_basket_outlined),
            ),
            label: t('કાર્ટ', 'कार्ट', 'Cart'),
          ),
        ],
      ),
    );
  }

  Widget _buildHome() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFFE4F4E9),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('તાજાં શાકભાજી',
                        style: TextStyle(
                            fontSize: 22, fontWeight: FontWeight.bold)),
                    SizedBox(height: 5),
                    Text('Fresh vegetables at your doorstep'),
                    SizedBox(height: 8),
                    Text('📍 Zadeshwar Road, Bharuch',
                        style: TextStyle(fontSize: 12)),
                  ],
                ),
              ),
              const Text('🥦', style: TextStyle(fontSize: 54)),
            ],
          ),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
  onPressed: () {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const MyOrdersPage(),
      ),
    );
  },
  icon: const Icon(Icons.shopping_bag_outlined),
  label: const Text('મારા ઓર્ડર્સ'),
),

const SizedBox(height: 10),

FilledButton.icon(
  onPressed: () {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const OrderTrackingPage(),
      ),
    );
  },
  icon: const Icon(Icons.local_shipping_outlined),
  label: const Text('ઓર્ડર ટ્રેક કરો'),
),

const SizedBox(height: 18),
        Text(t('શાકભાજી પસંદ કરો', 'सब्ज़ियाँ चुनें', 'Choose vegetables'),
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        TextField(
  decoration: InputDecoration(
    hintText: t(
      'શાકભાજી શોધો...',
      'सब्ज़ियाँ खोजें...',
      'Search vegetables...',
    ),
    prefixIcon: const Icon(Icons.search),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
    ),
  ),
  onChanged: (value) {
    setState(() {
      searchQuery = value;
    });
  },
),
const SizedBox(height: 12),
        SingleChildScrollView(
  scrollDirection: Axis.horizontal,
  child: Row(
    children: categories.map((category) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(category),
          selected: selectedCategory == category,
          onSelected: (selected) {
            setState(() {
              selectedCategory = category;
            });
          },
        ),
      );
    }).toList(),
  ),
),
const SizedBox(height: 12),

if (loadingVegetables)
  const Center(
    child: CircularProgressIndicator(),
  )
else if (vegetables.isEmpty)
  const Center(
    child: Text('હાલમાં કોઈ શાકભાજી ઉપલબ્ધ નથી.'),
  )
else
  Builder(
    builder: (context) {
      final filteredVegetables = vegetables.where((p) {
        final name = language == 'हिन्दी'
            ? p.hi
            : language == 'English'
                ? p.en
                : p.gu;

        final matchesSearch =
            name.toLowerCase().contains(searchQuery.toLowerCase());

        final matchesCategory = selectedCategory == 'બધા' ||
            p.category == selectedCategory;

        return matchesSearch && matchesCategory;
      }).toList();

      return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: filteredVegetables.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.92,
          ),
          itemBuilder: (context, i) {
            final p = filteredVegetables[i];
            final selectedWeight = selectedWeights[p.id] ?? '1kg';
            final qty = cart['${p.id}_$selectedWeight'] ?? 0;
            final name = language == 'हिन्दी'
                ? p.hi
                : language == 'English'
                    ? p.en
                    : p.gu;
            return Card(
              elevation: 0,
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: Colors.green.shade100),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
  child: Center(
    child: p.imageUrl.isNotEmpty
        ? Image.network(
            p.imageUrl,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) {
              return Text(
                p.emoji,
                style: const TextStyle(fontSize: 54),
              );
            },
          )
        : Text(
            p.emoji,
            style: const TextStyle(fontSize: 54),
          ),
  ),
), 
                    Text(name,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w600)),
                    DropdownButton<String>(
  value: selectedWeight,
  isExpanded: true,
  items: const [
    DropdownMenuItem(value: '250g', child: Text('250 ગ્રામ')),
    DropdownMenuItem(value: '500g', child: Text('500 ગ્રામ')),
    DropdownMenuItem(value: '1kg', child: Text('1 કિલો')),
  ],
  onChanged: (value) {
    if (value != null) {
      setState(() {
        selectedWeights[p.id] = value;
      });
    }
  },
),
Text(
  '₹${priceFor(p, selectedWeight)}',
  style: TextStyle(color: Colors.grey.shade700),
),
                    const SizedBox(height: 7),
                    if (qty == 0)
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.tonal(
                          onPressed: () => changeQty(p, selectedWeight, 1),
                          child: Text(t('ઉમેરો +', 'जोड़ें +', 'Add +')),
                        ),
                      )
                    else
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          IconButton.filledTonal(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => changeQty(p, selectedWeight, -1),
                            icon: const Icon(Icons.remove),
                          ),
                          Text('$qty',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                          IconButton.filled(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => changeQty(p, selectedWeight, 1),
                              icon: const Icon(Icons.add),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            );
          },
        );
       },
     ),
  ],
 );
  }

  Widget _buildCart() {
    final chosen = cart.entries
    .where((entry) => entry.value > 0)
    .toList();

return ListView(
  padding: const EdgeInsets.all(16),
  children: [
    Text(
      t('તમારી ટોપલી', 'आपकी टोकरी', 'Your basket'),
      style: const TextStyle(
        fontSize: 21,
        fontWeight: FontWeight.bold,
      ),
    ),
    const SizedBox(height: 12),

    if (chosen.isEmpty)
      Padding(
        padding: const EdgeInsets.only(top: 50),
        child: Center(
          child: Text(
            t('તમારી ટોપલી ખાલી છે', 'आपकी टोकरी खाली है',
                'Your basket is empty'),
          ),
        ),
      ),

    ...chosen.map((entry) {
  final p = vegetables.firstWhere(
    (v) => v.id == entry.key.split('_').first,
  );
  final weight = entry.key.split('_').last;
  final qty = entry.value;

      return Card(
        color: Colors.white,
        elevation: 0,
        child: ListTile(
          leading: SizedBox(
  width: 50,
  height: 50,
  child: p.imageUrl.isNotEmpty
      ? Image.network(
          p.imageUrl,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) {
            return Text(p.emoji);
          },
        )
      : Text(p.emoji),
),
          title: Text(
            language == 'हिन्दी'
                ? p.hi
                : language == 'English'
                    ? p.en
                    : p.gu,
          ),
          subtitle: Text('$weight • ₹${priceFor(p, weight)} × $qty'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                onPressed: () => changeQty(p, weight, -1),
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text('$qty'),
              IconButton(
                onPressed: () => changeQty(p, weight, 1),
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
        ),
      );
    }),

    if (chosen.isNotEmpty) ...[
      const SizedBox(height: 12),
      _summaryRow(
        t('શાકભાજીનો કુલ', 'सब्ज़ियों का कुल', 'Subtotal'),
        '₹$subtotal',
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => CheckoutPage(
              subtotal: subtotal,
              customerPhone: '',
              items: chosen.map((entry) {
  final p = vegetables.firstWhere(
    (v) => v.id == entry.key.split('_').first,
  );
  final weight = entry.key.split('_').last;
  final qty = entry.value;

  return {
                'vegetableId': p.id,
                'gu': p.gu,
                'hi': p.hi,
                'en': p.en,
                'weight': weight,
                'price': priceFor(p, weight),
                'quantity': qty,
                'imageUrl': p.imageUrl,
              };
              }).toList(),
            ),
          ),
        ),
        child: Text(
          t('ઓર્ડર આગળ વધારો', 'आगे बढ़ें', 'Continue to checkout'),
        ),
      ),
    ],
  ],
);
}

Widget _summaryRow(String label, String value) => Row(
  mainAxisAlignment: MainAxisAlignment.spaceBetween,
  children: [
    Text(label),
    Text(
      value,
      style: const TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.bold,
      ),
    ),
  ],
);
}

class CheckoutPage extends StatefulWidget {
  final int subtotal;
  final String customerPhone;
  final List<Map<String, dynamic>> items;

  const CheckoutPage({
    super.key,
    required this.subtotal,
    required this.customerPhone,
    required this.items,
  });

  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  static const String mapsApiKey =
    String.fromEnvironment('MAPS_API_KEY');

bool calculatingDistance = false;
  double? selectedLatitude;
  double? selectedLongitude;
  final name = TextEditingController();
  final phone = TextEditingController();
  final address = TextEditingController();
  final distance = TextEditingController();
  @override
void initState() {
  super.initState();

  phone.text =
      verifiedPhone?.replaceFirst('+91', '') ?? '';
}
  
String? get verifiedPhone =>
    FirebaseAuth.instance.currentUser?.phoneNumber;

String payment = 'Cash on Delivery';
  
Future<void> calculateDistance() async {
  if (address.text.trim().length < 10) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('કૃપા કરીને પૂરું સરનામું લખો.'),
      ),
    );
    return;
  }

  if (mapsApiKey.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Google Maps Demo Key ઉપલબ્ધ નથી.'),
      ),
    );
    return;
  }

  setState(() => calculatingDistance = true);

  try {
    final url = Uri.parse(
      'https://routes.googleapis.com/directions/v2:computeRoutes',
    );

    final response = await http.post(
      url,
      headers: {
        'Content-Type': 'application/json',
        'X-Goog-Api-Key': mapsApiKey,
        'X-Goog-FieldMask': 'routes.distanceMeters',
      },
      body: jsonEncode({
        'origin': {
          'address':
              'Near Chamunda Mata Mandir, Zadeshwar Road, Bharuch, Gujarat, India',
        },
        'destination': {
          'address': '${address.text.trim()}, Gujarat, India',
        },
        'travelMode': 'DRIVE',
        'routingPreference': 'TRAFFIC_UNAWARE',
      }),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final routes = data['routes'] as List? ?? [];

      if (routes.isEmpty) {
        throw Exception('રસ્તો મળ્યો નથી. સરનામું તપાસો.');
      }

      final meters = routes.first['distanceMeters'] as num;
      final kmValue = meters / 1000;

      if (!mounted) return;

      setState(() {
        distance.text = kmValue.toStringAsFixed(2);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'દુકાનથી ઘરનું અંતર: ${kmValue.toStringAsFixed(2)} KM',
          ),
        ),
      );
    } else {
      throw Exception(
        'Google Maps Error: ${response.statusCode}',
      );
    }
  } catch (e) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('અંતર ગણવામાં ભૂલ: $e')),
    );
  } finally {
    if (mounted) {
      setState(() => calculatingDistance = false);
    }
  }
}
  

Future<void> openUpiPayment() async {
  final uri = Uri.parse(
    'upi://pay?pa=9106827825-t6c3@axl&pn=Maa%20Chamunda%20Vegetable&am=${widget.subtotal + deliveryFee}&cu=INR',
  );

  await launchUrl(
    uri,
    mode: LaunchMode.externalApplication,
  );
}

int get km =>
    (double.tryParse(distance.text) ?? 0).ceil().clamp(0, 1000);

int get deliveryFee {
  if (widget.subtotal >= 499) {
    return (km - 3).clamp(0, 1000) * 10;
  }
  return km * 10;
}

@override
void dispose() {
  name.dispose();
  phone.dispose();
  address.dispose();
  distance.dispose();
  super.dispose();
}
  
    Future<bool> placeOrder() async {
  try {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null || user.phoneNumber == null) {
      throw Exception('પહેલાં OTPથી Login કરો.');
    }

    final verifiedPhone = user.phoneNumber!;
    final phoneNumber = verifiedPhone.replaceFirst('+91', '');

    final orderRef =
        FirebaseFirestore.instance.collection('orders').doc();

    final trackingId = orderRef.id.substring(0, 8).toUpperCase();

 await orderRef.set({
  'trackingId': trackingId,
  'customerName': name.text.trim(),
  'phone': phoneNumber,
  'phoneE164': '+91${phoneNumber.trim()}',
  'statusUpdatedAt': FieldValue.serverTimestamp(),
  'address': address.text.trim(),
  'latitude': selectedLatitude,
  'longitude': selectedLongitude,
  'distanceKm': km,
  'items': widget.items,
  'subtotal': widget.subtotal,
  'deliveryFee': deliveryFee,
  'total': widget.subtotal + deliveryFee,
  'payment': payment,
  'status': payment == 'UPI' ? 'Payment Pending' : 'New',
  'notificationEligible': true,
  'notificationSent': false,
  'notificationSentTokens': [],
  'createdAt': FieldValue.serverTimestamp(),
});
      if (!mounted) return false;

await showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (dialogContext) => AlertDialog(
    title: const Text('ઓર્ડર સફળતાપૂર્વક નોંધાયો!'),
    content: Text(
      'તમારો Tracking ID:\n$trackingId\n\nઆ ID સાચવી રાખજો.',
      style: const TextStyle(fontSize: 18),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialogContext),
        child: const Text('બરાબર'),
      ),
    ],
  ),
);
      
if (payment != 'UPI') {
  if (!mounted) return false;
  Navigator.pop(context);
}

return true;

} catch (e) {
  if (!mounted) return false;

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('ઓર્ડર નોંધવામાં ભૂલ: $e')),
  );
  return false;
}
    }
  
  @override
  Widget build(BuildContext context) {
    final total = widget.subtotal + deliveryFee;
    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Delivery details',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          TextField(
              controller: name,
              decoration: const InputDecoration(
                  labelText: 'Customer name', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                  labelText: 'Mobile number', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(
  controller: address,
  maxLines: 3,
  decoration: const InputDecoration(
    labelText: 'ઘર નંબર સાથે પૂરું સરનામું',
    hintText: 'ઘર નંબર, સોસાયટી, રોડ, વિસ્તાર, શહેર, પિનકોડ',
    border: OutlineInputBorder(),
  ),
),
          const SizedBox(height: 18),
          const Text('Distance from shop (KM)',
              style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TextField(
  controller: distance,
  readOnly: true,
  decoration: const InputDecoration(
    border: OutlineInputBorder(),
    labelText: 'દુકાનથી ઘરનું અંતર (KM)',
    hintText: 'પહેલાં અંતર ગણો',
    helperText: 'Google Mapsથી અંતર આપમેળે ગણાશે.',
    suffixIcon: Icon(Icons.lock_outline),
  ),
),
          const SizedBox(height: 10),

SizedBox(
  width: double.infinity,
  child: ElevatedButton.icon(
    onPressed: calculatingDistance
        ? null
        : calculateDistance,
    icon: calculatingDistance
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
            ),
          )
        : const Icon(Icons.directions),
    label: Text(
      calculatingDistance
          ? 'અંતર ગણાઈ રહ્યું છે...'
          : 'દુકાનથી ઘરનું અંતર ગણો',
    ),
  ),
),

const SizedBox(height: 12),
          const Text('Payment method',
              style: TextStyle(fontWeight: FontWeight.w600)),
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            value: 'Cash on Delivery',
            groupValue: payment,
            onChanged: (v) => setState(() => payment = v!),
            title: const Text('Cash on Delivery'),
          ),
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            value: 'UPI',
            groupValue: payment,
            onChanged: (v) => setState(() => payment = v!),
            title: const Text('UPI (સીધી ચુકવણી)'),
          ),
          const Divider(),
          _line('Vegetable subtotal', '₹${widget.subtotal}'),
          _line('Delivery charge', '₹$deliveryFee'),
          _line('Total', '₹$total', bold: true),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: () async {
  if (name.text.trim().isEmpty ||
    phone.text.trim().length != 10 ||
    address.text.trim().length < 10 ||
    km <= 0 ){
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
        'Please enter valid name, mobile number and full address.',
    ),
    ),
    );
    return;
  }

  if (payment == 'UPI') {
  final success = await placeOrder();
  if (!success || !mounted) return;
  await openUpiPayment();
} else {
  await placeOrder();
  }
},
            child: const Text('Place order'),
          ),
          const SizedBox(height: 8),
          const Text(
            'UPI ID configured for the project: 9106827825-t6c3@axl\nLive payment verification must be added before accepting real payments.',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ],
      ),
    );
  }

  Widget _line(String label, String value, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label,
                style: TextStyle(
                    fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
            Text(value,
                style: TextStyle(
                    fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                    fontSize: bold ? 18 : 14)),
          ],
        ),
      );
}

class AddVegetablePage extends StatefulWidget {
  const AddVegetablePage({super.key});

  @override
  State<AddVegetablePage> createState() => _AddVegetablePageState();
}

class _AddVegetablePageState extends State<AddVegetablePage> {
  final guController = TextEditingController();
  final hiController = TextEditingController();
  final enController = TextEditingController();
  final price250Controller = TextEditingController();
  final price500Controller = TextEditingController();
  final price1kgController = TextEditingController();
  final categoryController = TextEditingController();

  XFile? selectedImage;
  bool uploading = false;

  @override
  void dispose() {
    guController.dispose();
    hiController.dispose();
    enController.dispose();
    price250Controller.dispose();
    price500Controller.dispose();
    price1kgController.dispose();
    categoryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('નવી શાકભાજી ઉમેરો'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            ElevatedButton.icon(
              onPressed: () async {
                final image = await pickVegetableImage();

                if (image != null) {
                  setState(() {
                    selectedImage = image;
                  });
                }
              },
              icon: const Icon(Icons.photo),
              label: const Text('ફોટો પસંદ કરો'),
            ),

            if (selectedImage != null)
              Image.file(
                File(selectedImage!.path),
                height: 120,
              ),

            const SizedBox(height: 12),

            TextField(
              controller: guController,
              decoration: const InputDecoration(
                labelText: 'ગુજરાતી નામ',
                border: OutlineInputBorder(),
              ),
            ),

            const SizedBox(height: 12),

            TextField(
              controller: hiController,
              decoration: const InputDecoration(
                labelText: 'हिंदी नाम',
                border: OutlineInputBorder(),
              ),
            ),

            const SizedBox(height: 12),

            TextField(
              controller: enController,
              decoration: const InputDecoration(
                labelText: 'English Name',
                border: OutlineInputBorder(),
              ),
            ),

            const SizedBox(height: 12),

TextField(
  controller: price250Controller,
  keyboardType: TextInputType.number,
  decoration: const InputDecoration(
    labelText: '250 ગ્રામનો ભાવ (₹)',
    border: OutlineInputBorder(),
  ),
),
const SizedBox(height: 12),
TextField(
  controller: price500Controller,
  keyboardType: TextInputType.number,
  decoration: const InputDecoration(
    labelText: '500 ગ્રામનો ભાવ (₹)',
    border: OutlineInputBorder(),
  ),
),
const SizedBox(height: 12),
TextField(
  controller: price1kgController,
  keyboardType: TextInputType.number,
  decoration: const InputDecoration(
    labelText: '1 કિલોનો ભાવ (₹)',
    border: OutlineInputBorder(),
  ),
),
            const SizedBox(height: 12),

DropdownButtonFormField<String>(
  decoration: const InputDecoration(
    labelText: 'શાકભાજીનો પ્રકાર પસંદ કરો',
    border: OutlineInputBorder(),
  ),
  items: const [
    DropdownMenuItem(
      value: 'પાંદડાવાળા શાક',
      child: Text('પાંદડાવાળા શાક'),
    ),
    DropdownMenuItem(
      value: 'મૂળવાળા શાક',
      child: Text('મૂળવાળા શાક'),
    ),
    DropdownMenuItem(
      value: 'કંદવાળા શાક',
      child: Text('કંદવાળા શાક'),
    ),
    DropdownMenuItem(
      value: 'ફળવાળા શાક',
      child: Text('ફળવાળા શાક'),
    ),
    DropdownMenuItem(
      value: 'ફૂલવાળા શાક',
      child: Text('ફૂલવાળા શાક'),
    ),
    DropdownMenuItem(
      value: 'મસાલાવાળા શાક',
      child: Text('મસાલાવાળા શાક'),
    ),
    DropdownMenuItem(
      value: 'અન્ય',
      child: Text('અન્ય'),
    ),
  ],
  onChanged: (value) {
    categoryController.text = value ?? '';
  },
),
            

            const SizedBox(height: 20),

            
            ElevatedButton(
  onPressed: uploading
      ? null
      : () async {
          if (guController.text.trim().isEmpty ||
              hiController.text.trim().isEmpty ||
              enController.text.trim().isEmpty ||
              price250Controller.text.trim().isEmpty ||
              price500Controller.text.trim().isEmpty ||
              price1kgController.text.trim().isEmpty ||
              selectedImage == null) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('બધી માહિતી ભરો અને ફોટો પસંદ કરો.'),
              ),
            );
            return;
          }

          final price250 =
              int.tryParse(price250Controller.text.trim());
          final price500 =
              int.tryParse(price500Controller.text.trim());
          final price1kg =
              int.tryParse(price1kgController.text.trim());

          if (price250 == null ||
              price250 <= 0 ||
              price500 == null ||
              price500 <= 0 ||
              price1kg == null ||
              price1kg <= 0) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('ત્રણેય ભાવ યોગ્ય રીતે લખો.'),
              ),
            );
            return;
          }

          setState(() {
            uploading = true;
          });

          try {
            final imageUrl =
                await uploadVegetableImage(selectedImage!);

            await adminFirestore
                .collection('vegetables')
                .add({
              'gu': guController.text.trim(),
              'hi': hiController.text.trim(),
              'en': enController.text.trim(),
              'price250': price250,
              'price500': price500,
              'price1kg': price1kg,
              'price': price1kg,
              'category': categoryController.text.trim(),
              'imageUrl': imageUrl,
              'available': true,
              'createdAt': FieldValue.serverTimestamp(),
            });

            if (!mounted) return;

            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('શાકભાજી સફળતાપૂર્વક સેવ થઈ ગઈ!'),
              ),
            );

            guController.clear();
            hiController.clear();
            enController.clear();
            price250Controller.clear();
            price500Controller.clear();
            price1kgController.clear();

            setState(() {
              selectedImage = null;
            });
          } catch (e) {
            if (!mounted) return;

            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('ભૂલ: $e')),
            );
          } finally {
            if (mounted) {
              setState(() {
                uploading = false;
              });
            }
          }
        },
  child: Text(
    uploading ? 'સેવ થઈ રહ્યું છે...' : 'શાકભાજી સેવ કરો',
  ),
),
          ],
        ),
      ),
    );
  }
}

class AdminDemoPage extends StatefulWidget {
  const AdminDemoPage({super.key});

  @override
  State<AdminDemoPage> createState() => _AdminDemoPageState();
}

class _AdminDemoPageState extends State<AdminDemoPage> {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();

  bool loading = false;
  String error = '';

  Future<void> login() async {
    setState(() {
      loading = true;
      error = '';
    });

    try {
      await adminAuth.signInWithEmailAndPassword(
        email: emailController.text.trim(),
        password: passwordController.text,
      );

      await saveAdminFcmToken();
      listenForAdminTokenRefresh();
    } on FirebaseAuthException catch (e) {
      setState(() {
        error = e.message ?? 'Login થઈ શક્યું નથી.';
      });
    } catch (e) {
      setState(() {
        error = 'કંઈક ભૂલ થઈ છે.';
      });
    }

    if (mounted) {
      setState(() {
        loading = false;
      });
    }
  }

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = adminAuth.currentUser;

    if (user == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Admin Login')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.lock, size: 60),
              const SizedBox(height: 20),
              TextField(
                controller: emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Admin Email',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 15),
              TextField(
                controller: passwordController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 15),
              if (error.isNotEmpty)
                Text(
                  error,
                  style: const TextStyle(color: Colors.red),
                ),
              ElevatedButton(
                onPressed: loading ? null : login,
                child: Text(
                  loading ? 'Please wait...' : 'Login',
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Maa Chamunda Admin'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await adminAuth.signOut();
              if (mounted) setState(() {});
            },
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: adminFirestore.collection('orders').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text('Dashboard Error: ${snapshot.error}'),
            );
          }

          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          
final orders = snapshot.data!.docs;
final now = DateTime.now();

final todayOrderDocs = orders.where((doc) {
  final createdAt = doc.data()['createdAt'] as Timestamp?;

  if (createdAt == null) return false;

  final date = createdAt.toDate();

  return date.year == now.year &&
      date.month == now.month &&
      date.day == now.day;
}).toList();

final todayOrders = todayOrderDocs.length;

double totalSales = 0;
double todaySales = 0;
int pendingOrders = 0;

for (final doc in orders) {
  final data = doc.data();
  final status = data['status'];

  if (status == 'New' || status == 'Payment Pending') {
    pendingOrders++;
  }

  if (status != 'Cancelled') {
    final amount = (data['total'] as num?)?.toDouble() ?? 0;
    totalSales += amount;

    final createdAt = data['createdAt'] as Timestamp?;

    if (createdAt != null) {
      final date = createdAt.toDate();

      if (date.year == now.year &&
          date.month == now.month &&
          date.day == now.day) {
        todaySales += amount;
      }
    }
  }
}
          
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Admin Dashboard',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 15),

              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.shopping_bag,
                    size: 35,
                    color: Colors.blue,
                  ),
                  title: const Text('કુલ ઓર્ડર'),
                  trailing: Text(
                    '${orders.length}',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),

              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.today,
                    size: 35,
                    color: Colors.orange,
                  ),
                  title: const Text('આજના ઓર્ડર'),
                  trailing: Text(
                    '$todayOrders',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),

              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.currency_rupee,
                    size: 35,
                    color: Colors.green,
                  ),
                  title: const Text('કુલ વેચાણ'),
                  trailing: Text(
                    '₹${totalSales.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              
              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.currency_rupee,
                    size: 35,
                    color: Colors.teal,
                  ),
                  title: const Text('આજનું વેચાણ'),
                  trailing: Text(
                    '₹${todaySales.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),

              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.pending_actions,
                    size: 35,
                    color: Colors.red,
                  ),
                  title: const Text('Pending Orders'),
                  trailing: Text(
                    '$pendingOrders',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              

              const SizedBox(height: 25),

              const Text(
                'શાકભાજી મેનેજમેન્ટ',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 20),

              ElevatedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) =>
                          const AddVegetablePage(),
                    ),
                  );
                },
                icon: const Icon(Icons.add),
                label: const Text('નવી શાકભાજી ઉમેરો'),
              ),

              const SizedBox(height: 12),

ElevatedButton.icon(
  onPressed: () {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) =>
            const AdminDeleteVegetablePage(),
      ),
    );
  },
  icon: const Icon(Icons.delete),
  label: const Text('શાકભાજી ડિલીટ કરો'),
), 

              ElevatedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) =>
                          const AdminOrdersPage(),
                    ),
                  );
                },
                icon: const Icon(Icons.receipt_long),
                label: const Text('ગ્રાહકના ઓર્ડર જુઓ'),
              ),

              const SizedBox(height: 12),

              ElevatedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) =>
                          const AdminFeedbackPage(),
                    ),
                  );
                },
                icon: const Icon(Icons.star),
                label: const Text('ગ્રાહકોના Feedback જુઓ'),
              ),
            ],
          );
        },
      ),
    );
  }
}
  
class AdminFeedbackPage extends StatelessWidget {
  const AdminFeedbackPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ગ્રાહકોના Feedback'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: adminFirestore
            .collectionGroup('feedback')
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text('Feedback મેળવવામાં ભૂલ: ${snapshot.error}'),
            );
          }

          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          final feedbacks = snapshot.data!.docs.toList();

          feedbacks.sort((a, b) {
            final aDate = a.data()['createdAt'] as Timestamp?;
            final bDate = b.data()['createdAt'] as Timestamp?;

            return (bDate?.millisecondsSinceEpoch ?? 0)
                .compareTo(aDate?.millisecondsSinceEpoch ?? 0);
          });
          final totalFeedback = feedbacks.length;

final averageRating = feedbacks.isEmpty
    ? 0.0
    : feedbacks.fold<double>(
          0,
          (sum, item) =>
              sum + ((item.data()['rating'] ?? 0) as num).toDouble(),
        ) /
        totalFeedback;

return ListView.builder(
  padding: const EdgeInsets.all(12),
  itemCount: feedbacks.length + 1,
  itemBuilder: (context, index) {

    if (index == 0) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              const Text(
                'Feedback Summary',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 15),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Column(
                    children: [
                      const Icon(Icons.reviews, size: 30),
                      Text(
                        '$totalFeedback',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Text('Total Feedback'),
                    ],
                  ),
                  Column(
                    children: [
                      const Icon(
                        Icons.star,
                        color: Colors.orange,
                        size: 30,
                      ),
                      Text(
                        averageRating.toStringAsFixed(1),
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Text('Average Rating'),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final feedbackDoc = feedbacks[index - 1];
    final feedback = feedbackDoc.data();

              final orderDoc = feedbackDoc.reference.parent.parent;

              if (orderDoc == null) {
                return const SizedBox.shrink();
              }

              return FutureBuilder<
                  DocumentSnapshot<Map<String, dynamic>>>(
                future: orderDoc.get(),
                builder: (context, orderSnapshot) {
                  final order = orderSnapshot.data?.data();

                  final rating = feedback['rating'] ?? 0;
                  final comment = feedback['comment'] ?? '';
                  final createdAt =
                      feedback['createdAt'] as Timestamp?;

                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '⭐ $rating / 5',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Colors.orange,
                            ),
                          ),
                          const SizedBox(height: 8),

                          Text(
                            'ગ્રાહક: ${order?['customerName'] ?? 'માહિતી નથી'}',
                          ),

                          Text(
                            'મોબાઇલ: ${order?['phone'] ?? 'માહિતી નથી'}',
                          ),

                          Text(
                            'ઓર્ડર ID: ${orderDoc.id}',
                          ),

                          const SizedBox(height: 8),

                          const Text(
                            'Comment:',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),

                          Text(
                            comment.toString().isEmpty
                                ? 'કોઈ Comment નથી.'
                                : comment.toString(),
                          ),

                          const SizedBox(height: 8),

                          Text(
                            createdAt == null
                                ? 'તારીખ: ઉપલબ્ધ નથી'
                                : 'તારીખ: ${createdAt.toDate()}',
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

class AdminOrdersPage extends StatelessWidget {
  const AdminOrdersPage({super.key});

  static const List<String> statuses = [
    'New',
    'Accepted',
    'Preparing',
    'Out for delivery',
    'Completed',
    'Cancelled',
  ];

  @override
Widget build(BuildContext context) {
  return Scaffold(
    appBar: AppBar(
      title: const Text('ગ્રાહકના ઓર્ડર'),
    ),
    body: StreamBuilder<QuerySnapshot>(
      stream: adminFirestore
          .collection('orders')
          .orderBy('createdAt', descending: true)
          .limit(20)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        if (snapshot.hasError) {
          return Center(
            child: Text('ભૂલ: ${snapshot.error}'),
          );
        }

        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return const Center(
            child: Text('હજુ કોઈ ઓર્ડર આવ્યો નથી.'),
          );
        }

          final orders = snapshot.data!.docs;

          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: orders.length,
            itemBuilder: (context, index) {
              final doc = orders[index];
              final order = doc.data() as Map<String, dynamic>;
              final currentStatus =
                  order['status']?.toString() ?? 'New';

              return Card(
                margin: const EdgeInsets.only(bottom: 14),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order['customerName'] ?? 'ગ્રાહક',
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text('મોબાઇલ: ${order['phone'] ?? ''}'),
                      Text('સરનામું: ${order['address'] ?? ''}'),
                      const SizedBox(height: 10),

ElevatedButton.icon(
  onPressed: () async {
    final customerAddress =
        order['address']?.toString().trim() ?? '';

    if (customerAddress.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ગ્રાહકનું સરનામું ઉપલબ્ધ નથી.'),
        ),
      );
      return;
    }

    final query = Uri.encodeComponent(
      '$customerAddress, Gujarat, India',
    );

    final url = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=$query',
    );

    await launchUrl(
      url,
      mode: LaunchMode.externalApplication,
    );
  },
  icon: const Icon(Icons.location_on),
  label: const Text('ગ્રાહકનું લોકેશન જુઓ'),
),
                      Text('કુલ રકમ: ₹${order['total'] ?? 0}'),
                      Text('ચુકવણી: ${order['payment'] ?? ''}'),
                      Text('પેમેન્ટ સ્થિતિ: ${order['paymentStatus'] ?? 'Pending'}'),
                      const Divider(),
                      const Text(
                        'ઓર્ડરની સ્થિતિ બદલો:',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        value: statuses.contains(currentStatus)
                            ? currentStatus
                            : 'New',
                        isExpanded: true,
                        items: statuses.map((status) {
                          return DropdownMenuItem(
                            value: status,
                            child: Text(status),
                          );
                        }).toList(),
                        onChanged: (newStatus) async {
                          if (newStatus == null) return;

                          try {
  await doc.reference.update({
  'status': newStatus,
  'statusUpdatedAt': FieldValue.serverTimestamp(),
  'customerStatusNotificationPending': true,
});

                            if (!context.mounted) return;

                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('ઓર્ડરની સ્થિતિ બદલાઈ ગઈ!'),
                              ),
                            );
                          } catch (e) {
                            if (!context.mounted) return;

                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('ભૂલ: $e')),
                            );
                          }
                        },
                      ),
                      const SizedBox(height: 12),
const Text(
  'પેમેન્ટ સ્થિતિ બદલો:',
  style: TextStyle(fontWeight: FontWeight.bold),
),
const SizedBox(height: 8),
DropdownButtonFormField<String>(
  value: ['Pending', 'Paid'].contains(
    order['paymentStatus']?.toString() ?? 'Pending',
  )
      ? (order['paymentStatus']?.toString() ?? 'Pending')
      : 'Pending',
  isExpanded: true,
  items: ['Pending', 'Paid'].map((status) {
    return DropdownMenuItem(
      value: status,
      child: Text(status),
    );
  }).toList(),
  onChanged: (newPaymentStatus) async {
    if (newPaymentStatus == null) return;

    try {
      await doc.reference.update({
        'paymentStatus': newPaymentStatus,
      });

      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('પેમેન્ટ સ્થિતિ બદલાઈ ગઈ!'),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ભૂલ: $e')),
      );
    }
  },
),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class OrderDetailsPage extends StatelessWidget {
  final String orderId;

  const OrderDetailsPage({
    super.key,
    required this.orderId,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ઓર્ડરની વિગતો'),
      ),
      body: FutureBuilder<DocumentSnapshot>(
        future: adminFirestore
            .collection('orders')
            .doc(orderId)
            .get(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          if (snapshot.hasError) {
            return Center(
              child: Text('ભૂલ: ${snapshot.error}'),
            );
          }

          if (!snapshot.hasData || !snapshot.data!.exists) {
            return const Center(
              child: Text('ઓર્ડર મળ્યો નથી.'),
            );
          }

          final order =
              snapshot.data!.data() as Map<String, dynamic>;

          final items = (order['items'] as List<dynamic>?) ?? [];

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'ઓર્ડર નંબર: ${order['trackingId'] ?? orderId}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Divider(),

              Text('ગ્રાહક: ${order['customerName'] ?? ''}'),
              Text('મોબાઇલ: ${order['phone'] ?? ''}'),
              Text('સરનામું: ${order['address'] ?? ''}'),
              Text('ચુકવણી: ${order['payment'] ?? ''}'),
              Text('ઓર્ડરની સ્થિતિ: ${order['status'] ?? 'New'}'),

              const SizedBox(height: 20),
              const Text(
                'શાકભાજીની વિગતો',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),

              ...items.map((item) {
                final vegetable =
                    Map<String, dynamic>.from(item as Map);

                final price =
                    (vegetable['price'] as num?)?.toInt() ?? 0;
                final quantity =
                    (vegetable['quantity'] as num?)?.toInt() ?? 0;
                final weight =
                    vegetable['weight']?.toString() ?? '';

                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 75,
                          height: 75,
                          child: (vegetable['imageUrl'] ?? '')
                                  .toString()
                                  .isNotEmpty
                              ? Image.network(
                                  vegetable['imageUrl'],
                                  fit: BoxFit.contain,
                                  errorBuilder:
                                      (context, error, stackTrace) {
                                    return const Icon(
                                      Icons.image_not_supported,
                                      size: 40,
                                    );
                                  },
                                )
                              : const Icon(
                                  Icons.image,
                                  size: 40,
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.start,
                            children: [
                              Text(
                                vegetable['gu']?.toString() ?? '',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text('વજન: $weight'),
                              Text('જથ્થો: $quantity'),
                              Text('ભાવ: ₹$price'),
                              Text(
                                'કુલ: ₹${price * quantity}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),

              const Divider(),
              _totalLine(
                'શાકભાજીનો કુલ',
                order['subtotal'],
              ),
              _totalLine(
                'ડિલિવરી ચાર્જ',
                order['deliveryFee'],
              ),
              _totalLine(
                'કુલ બિલ',
                order['total'],
                bold: true,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _totalLine(
    String title,
    dynamic amount, {
    bool bold = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(
              fontWeight:
                  bold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          Text(
            '₹${amount ?? 0}',
            style: TextStyle(
              fontSize: bold ? 19 : 15,
              fontWeight:
                  bold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }
}

class MyOrdersPage extends StatefulWidget {
  const MyOrdersPage({super.key});

  @override
  State<MyOrdersPage> createState() =>
    _MyOrdersPageState();
}

class _MyOrdersPageState
    extends State<MyOrdersPage> {
  final phoneController = TextEditingController();
  final otpController = TextEditingController();
  final trackingController = TextEditingController();

  String? verificationId;
  String? verifiedPhone;
  String? orderStatus;

  List<Map<String, dynamic>> myOrders = [];

  bool loading = false;
  String message = '';

  Future<void> sendOtp() async {
    final phoneInput = phoneController.text.trim();
    final phone = phoneInput.startsWith('+91')
        ? phoneInput
        : '+91$phoneInput';

    if (!RegExp(r'^\+91[0-9]{10}$').hasMatch(phone)) {
      setState(() {
        message = 'યોગ્ય 10 અંકનો મોબાઇલ નંબર લખો.';
      });
      return;
    }

    setState(() {
      loading = true;
      message = '';
    });

    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: phone,
        verificationCompleted: (credential) async {
          await FirebaseAuth.instance.signInWithCredential(
            credential,
          );

          if (!mounted) return;

          setState(() {
            verifiedPhone =
                FirebaseAuth.instance.currentUser?.phoneNumber;
            loading = false;
            message = 'મોબાઇલ નંબર ચકાસાઈ ગયો.';
          });

          await fetchMyOrders();
        },
        verificationFailed: (e) {
          if (!mounted) return;

          setState(() {
            loading = false;
            message = 'OTP મોકલવામાં ભૂલ: ${e.message}';
          });
        },
        codeSent: (id, token) {
          if (!mounted) return;

          setState(() {
            verificationId = id;
            loading = false;
            message = 'OTP મોકલાઈ ગયો. હવે OTP લખો.';
          });
        },
        codeAutoRetrievalTimeout: (id) {
          verificationId = id;
        },
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
        message = 'ભૂલ: $e';
      });
    }
  }

  Future<void> verifyOtp() async {
    if (verificationId == null ||
        otpController.text.trim().isEmpty) {
      setState(() {
        message = 'OTP લખો.';
      });
      return;
    }

    setState(() {
      loading = true;
      message = '';
    });

    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: verificationId!,
        smsCode: otpController.text.trim(),
      );

      await FirebaseAuth.instance.signInWithCredential(
        credential,
      );

      if (!mounted) return;

      setState(() {
        verifiedPhone =
            FirebaseAuth.instance.currentUser?.phoneNumber;
        loading = false;
        message = 'મોબાઇલ નંબર ચકાસાઈ ગયો.';
      });

      await fetchMyOrders();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
        message = 'OTP ખોટો છે અથવા સમય પૂરો થયો છે.';
      });
    }
  }

  Future<void> fetchMyOrders() async {
    final phone = FirebaseAuth.instance.currentUser?.phoneNumber;

    if (phone == null) return;

    setState(() {
      loading = true;
      message = '';
    });

    try {
      final result = await FirebaseFirestore.instance
          .collection('orders')
          .where('phoneE164', isEqualTo: phone)
          .get();

      if (!mounted) return;

      setState(() {
        myOrders = result.docs.map((doc) {
          final data = doc.data();
          data['documentId'] = doc.id;
          return data;
        }).toList();

        myOrders.sort((a, b) {
          final aDate = a['createdAt'] as Timestamp?;
          final bDate = b['createdAt'] as Timestamp?;

          return (bDate?.millisecondsSinceEpoch ?? 0)
              .compareTo(
            aDate?.millisecondsSinceEpoch ?? 0,
          );
        });

        loading = false;

        if (myOrders.isEmpty) {
          message = 'આ મોબાઇલ નંબરથી કોઈ ઓર્ડર મળ્યો નથી.';
        }
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
        message = 'ઓર્ડર મેળવવામાં ભૂલ: $e';
      });
    }
  }

  Future<void> trackOrder() async {
    final trackingId =
        trackingController.text.trim().toUpperCase();

    if (verifiedPhone == null) {
      setState(() {
        message = 'પહેલાં મોબાઇલ નંબર ચકાસો.';
      });
      return;
    }

    if (trackingId.isEmpty) {
      setState(() {
        message = 'Tracking ID લખો.';
      });
      return;
    }

    setState(() {
      loading = true;
      orderStatus = null;
      message = '';
    });

    try {
      final result = await FirebaseFirestore.instance
          .collection('orders')
          .where('trackingId', isEqualTo: trackingId)
          .where('phoneE164', isEqualTo: verifiedPhone)
          .limit(1)
          .get();

      if (!mounted) return;

      setState(() {
        loading = false;

        if (result.docs.isEmpty) {
          message =
              'ઓર્ડર મળ્યો નથી. Tracking ID તપાસો.';
        } else {
          orderStatus = result.docs.first
                  .data()['status']
                  ?.toString() ??
              'New';
        }
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
        message = 'ઓર્ડર શોધવામાં ભૂલ: $e';
      });
    }
  }

  Future<void> copyTrackingId(String id) async {
    await Clipboard.setData(
      ClipboardData(text: id),
    );

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Tracking ID Copy થઈ ગયો!'),
      ),
    );
  }
  Future<void> cancelOrder(
  Map<String, dynamic> order,
) async {
  final orderId = order['documentId']?.toString();

  if (orderId == null || orderId.isEmpty) return;

  final status = order['status']?.toString();

  if (status != 'New' && status != 'Accepted') {
    return;
  }

  setState(() {
    loading = true;
    message = '';
  });

  try {
    await FirebaseFirestore.instance
        .collection('orders')
        .doc(orderId)
        .update({
      'status': 'Cancelled',
    });

    await fetchMyOrders();

    if (!mounted) return;

    setState(() {
      message = 'તમારો ઓર્ડર Cancel થઈ ગયો છે.';
    });
  } catch (e) {
    if (!mounted) return;

    setState(() {
      loading = false;
      message = 'ઓર્ડર Cancel થઈ શક્યો નથી: $e';
    });
  }
}
Future<void> giveFeedback(
  Map<String, dynamic> order,
) async {
  int rating = 5;
  final commentController = TextEditingController();

  await showDialog(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('તમારો Feedback આપો'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('અમારી સર્વિસને કેટલા Star આપશો?'),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(5, (index) {
                    return IconButton(
                      onPressed: () {
                        setDialogState(() {
                          rating = index + 1;
                        });
                      },
                      icon: Icon(
                        Icons.star,
                        color: index < rating
                            ? Colors.amber
                            : Colors.grey,
                        size: 30,
                      ),
                    );
                  }),
                ),
                TextField(
                  controller: commentController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    hintText: 'તમારો અભિપ્રાય લખો',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                },
                child: const Text('પાછા જાઓ'),
              ),
              ElevatedButton(
                onPressed: () async {
                  try {
                    final user =
                        FirebaseAuth.instance.currentUser;

                    if (user == null) return;

                    final orderId =
                        order['documentId'].toString();

                    await FirebaseFirestore.instance
                        .collection('orders')
                        .doc(orderId)
                        .collection('feedback')
                        .doc(user.uid)
                        .set({
                      'rating': rating,
                      'comment': commentController.text.trim(),
                      'createdAt': FieldValue.serverTimestamp(),
                    });

                    if (!dialogContext.mounted) return;

                    Navigator.pop(dialogContext);

                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Feedback સફળતાપૂર્વક સેવ થયો!'),
                      ),
                    );
                  } catch (e) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('ભૂલ: $e')),
                    );
                  }
                },
                child: const Text('Submit'),
              ),
            ],
          );
        },
      );
    },
  );

  commentController.dispose();
}
 @override
  void dispose() {
    phoneController.dispose();
    otpController.dispose();
    trackingController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('મારા ઓર્ડર્સ'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'મોબાઇલ નંબર ચકાસો',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),

            TextField(
              controller: phoneController,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'મોબાઇલ નંબર (10 અંક)',
              ),
            ),

            const SizedBox(height: 10),

            ElevatedButton(
              onPressed: loading ? null : sendOtp,
              child: const Text('OTP મોકલો'),
            ),

            TextField(
              controller: otpController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'OTP લખો',
              ),
            ),

            const SizedBox(height: 10),

            ElevatedButton(
              onPressed: loading ? null : verifyOtp,
              child: const Text('OTP ચકાસો'),
            ),

            const Divider(height: 35),

            const Text(
              'તમારા બધા ઓર્ડર્સ',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 10),

            if (loading)
              const Center(
                child: CircularProgressIndicator(),
              ),

            if (message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(message),
              ),

            if (myOrders.isNotEmpty)
              ...myOrders.map((order) {
                final id =
                    order['trackingId']?.toString() ?? '';

                final status =
                    order['status']?.toString() ?? 'New';

                return Card(
                  margin: const EdgeInsets.only(bottom: 14),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment:
                          CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Tracking ID',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        Row(
                          children: [
                            Expanded(
                              child: SelectableText(
                                id,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () =>
                                  copyTrackingId(id),
                              icon: const Icon(
                                Icons.copy,
                              ),
                              tooltip: 'Copy Tracking ID',
                            ),
                          ],
                        ),

                        const Divider(),

                        Text(
                          'ઓર્ડરની સ્થિતિ: $status',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        Text(
                          'કુલ રકમ: ₹${order['total'] ?? 0}',
                        ),
                        const SizedBox(height: 5),

Text(
  'પેમેન્ટ પ્રકાર: ${order['payment'] ?? ''}',
),

Text(
  'પેમેન્ટ સ્થિતિ: ${order['paymentStatus'] ?? 'Pending'}',
  style: TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.bold,
    color: order['paymentStatus'] == 'Paid'
        ? Colors.green
        : Colors.orange,
  ),
),
                        if (status == 'Completed')
  StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
    stream: FirebaseFirestore.instance
        .collection('orders')
        .doc(order['documentId'].toString())
        .collection('feedback')
        .doc(FirebaseAuth.instance.currentUser!.uid)
        .snapshots(),
    builder: (context, snapshot) {
      if (snapshot.hasData && snapshot.data!.exists) {
        return const Text(
          '⭐ Feedback Submitted',
          style: TextStyle(
            color: Colors.green,
            fontWeight: FontWeight.bold,
          ),
        );
      }

      if (snapshot.hasError) {
        return const Text('Feedback તપાસી શકાયું નથી');
      }

      if (snapshot.connectionState == ConnectionState.waiting) {
        return const CircularProgressIndicator();
      }

      return ElevatedButton.icon(
        onPressed: () => giveFeedback(order),
        icon: const Icon(Icons.star),
        label: const Text('Feedback આપો'),
      );
    },
  ),
                        if (status == 'New')
  TextButton.icon(
    onPressed: loading
        ? null
        : () => cancelOrder(order),
    icon: const Icon(
      Icons.cancel,
      color: Colors.red,
    ),
    label: const Text(
      'ઓર્ડર Cancel કરો',
      style: TextStyle(color: Colors.red),
    ),
  ),
                      ],
                    ),
                  ),
                );
              }),

            if (verifiedPhone != null)
              OutlinedButton.icon(
                onPressed: loading ? null : fetchMyOrders,
                icon: const Icon(Icons.refresh),
                label: const Text('ઓર્ડર ફરીથી જુઓ'),
              ),
          ],
        ),
      ),
    );
  }
}

class OrderTrackingPage extends StatefulWidget {
  const OrderTrackingPage({super.key});

  @override
  State<OrderTrackingPage> createState() =>
      _OrderTrackingPageState();
}

class _OrderTrackingPageState
    extends State<OrderTrackingPage> {
  final phoneController = TextEditingController();
  final otpController = TextEditingController();
  final trackingController = TextEditingController();

  String? verificationId;
  String? verifiedPhone;
  String? orderStatus;

  bool loading = false;
  String message = '';

  Future<void> sendOtp() async {
    final input = phoneController.text.trim();
    final phone = input.startsWith('+91')
        ? input
        : '+91$input';

    if (!RegExp(r'^\+91[0-9]{10}$').hasMatch(phone)) {
      setState(() {
        message = 'યોગ્ય 10 અંકનો મોબાઇલ નંબર લખો.';
      });
      return;
    }

    setState(() {
      loading = true;
      message = '';
    });

    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: phone,
        verificationCompleted: (credential) async {
          await FirebaseAuth.instance.signInWithCredential(
            credential,
          );

          if (!mounted) return;

          setState(() {
            verifiedPhone =
                FirebaseAuth.instance.currentUser?.phoneNumber;
            loading = false;
            message = 'મોબાઇલ નંબર ચકાસાઈ ગયો.';
          });
        },
        verificationFailed: (e) {
          if (!mounted) return;

          setState(() {
            loading = false;
            message = 'OTP મોકલવામાં ભૂલ: ${e.message}';
          });
        },
        codeSent: (id, token) {
          if (!mounted) return;

          setState(() {
            verificationId = id;
            loading = false;
            message = 'OTP મોકલાઈ ગયો. હવે OTP લખો.';
          });
        },
        codeAutoRetrievalTimeout: (id) {
          verificationId = id;
        },
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
        message = 'ભૂલ: $e';
      });
    }
  }

  Future<void> verifyOtp() async {
    if (verificationId == null ||
        otpController.text.trim().isEmpty) {
      setState(() {
        message = 'OTP લખો.';
      });
      return;
    }

    setState(() {
      loading = true;
      message = '';
    });

    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: verificationId!,
        smsCode: otpController.text.trim(),
      );

      await FirebaseAuth.instance.signInWithCredential(
        credential,
      );

      if (!mounted) return;

      setState(() {
        verifiedPhone =
            FirebaseAuth.instance.currentUser?.phoneNumber;
        loading = false;
        message = 'મોબાઇલ નંબર ચકાસાઈ ગયો.';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
        message = 'OTP ખોટો છે અથવા સમય પૂરો થયો છે.';
      });
    }
  }

  Future<void> trackOrder() async {
    final trackingId =
        trackingController.text.trim().toUpperCase();

    if (verifiedPhone == null) {
      setState(() {
        message = 'પહેલાં મોબાઇલ નંબર ચકાસો.';
      });
      return;
    }

    if (trackingId.isEmpty) {
      setState(() {
        message = 'Tracking ID લખો.';
      });
      return;
    }

    setState(() {
      loading = true;
      orderStatus = null;
      message = '';
    });

    try {
      final result = await FirebaseFirestore.instance
          .collection('orders')
          .where('trackingId', isEqualTo: trackingId)
          .where('phoneE164', isEqualTo: verifiedPhone)
          .limit(1)
          .get();

      if (!mounted) return;

      setState(() {
        loading = false;

        if (result.docs.isEmpty) {
          message = 'ઓર્ડર મળ્યો નથી. Tracking ID તપાસો.';
        } else {
          orderStatus = result.docs.first
                  .data()['status']
                  ?.toString() ??
              'New';
          message = 'ઓર્ડર મળી ગયો.';
        }
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
        message = 'ઓર્ડર શોધવામાં ભૂલ: $e';
      });
    }
  }

  @override
  void dispose() {
    phoneController.dispose();
    otpController.dispose();
    trackingController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ઓર્ડર ટ્રેક કરો'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(
              Icons.local_shipping_outlined,
              size: 65,
              color: Colors.green,
            ),

            const SizedBox(height: 15),

            const Text(
              'તમારો ઓર્ડર ટ્રેક કરો',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 20),

            TextField(
              controller: phoneController,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'મોબાઇલ નંબર (10 અંક)',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.phone),
              ),
            ),

            const SizedBox(height: 10),

            ElevatedButton(
              onPressed: loading ? null : sendOtp,
              child: const Text('OTP મોકલો'),
            ),

            const SizedBox(height: 10),

            TextField(
              controller: otpController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'OTP લખો',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.lock_outline),
              ),
            ),

            const SizedBox(height: 10),

            ElevatedButton(
              onPressed: loading ? null : verifyOtp,
              child: const Text('OTP ચકાસો'),
            ),

            const Divider(height: 35),

            TextField(
              controller: trackingController,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Tracking ID લખો',
                hintText: 'તમારો Tracking ID',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.confirmation_number),
              ),
            ),

            const SizedBox(height: 15),

            FilledButton.icon(
              onPressed: loading ? null : trackOrder,
              icon: const Icon(Icons.search),
              label: const Text('ઓર્ડર શોધો'),
            ),

            if (loading)
              const Padding(
                padding: EdgeInsets.all(15),
                child: Center(
                  child: CircularProgressIndicator(),
                ),
              ),

            if (message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 15),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                ),
              ),

            if (orderStatus != null)
              Card(
                margin: const EdgeInsets.only(top: 15),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.check_circle,
                        color: Colors.green,
                        size: 45,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'તમારા ઓર્ડરની સ્થિતિ',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        orderStatus!,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.green,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class MapPickerPage extends StatefulWidget {
  const MapPickerPage({super.key});

  @override
  State<MapPickerPage> createState() => _MapPickerPageState();
}

class _MapPickerPageState extends State<MapPickerPage> {
  LatLng selectedLocation = const LatLng(21.7051, 72.9959);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('લોકેશન પસંદ કરો'),
      ),
      body: FlutterMap(
        options: MapOptions(
          initialCenter: selectedLocation,
          initialZoom: 15,
          maxZoom: 19,
          onTap: (tapPosition, point) {
            setState(() {
              selectedLocation = point;
            });
          },
        ),
        children: [
          TileLayer(
            urlTemplate:
                'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName:
                'com.example.maa_chamunda_vegetable',
            maxNativeZoom: 19,
          ),
          MarkerLayer(
            markers: [
              Marker(
                point: selectedLocation,
                width: 50,
                height: 50,
                child: const Icon(
                  Icons.location_on,
                  color: Colors.red,
                  size: 45,
                ),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          Navigator.pop(context, {
            'latitude': selectedLocation.latitude,
            'longitude': selectedLocation.longitude,
          });
        },
        label: const Text('આ લોકેશન પસંદ કરો'),
        icon: const Icon(Icons.check),
      ),
    );
  }
}
class AdminDeleteVegetablePage extends StatelessWidget {
  const AdminDeleteVegetablePage({super.key});

  Future<void> deleteVegetable(
    BuildContext context,
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    final data = doc.data()!;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('શાકભાજી ડિલીટ કરો?'),
          content: Text(
            '${data['gu'] ?? data['en'] ?? ''} ડિલીટ કરવી છે?',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('ના'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              child: const Text('હા, ડિલીટ કરો'),
            ),
          ],
        );
      },
    );

    if (confirm != true) return;

    try {
      await adminFirestore
          .collection('vegetables')
          .doc(doc.id)
          .delete();

      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('શાકભાજી સફળતાપૂર્વક ડિલીટ થઈ ગઈ!'),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ભૂલ: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('શાકભાજી ડિલીટ કરો'),
      ),
      body: StreamBuilder<
          QuerySnapshot<Map<String, dynamic>>>(
        stream: adminFirestore
            .collection('vegetables')
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('ડેટા લોડ કરવામાં ભૂલ થઈ.'),
            );
          }

          if (snapshot.connectionState ==
              ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          final vegetables = snapshot.data!.docs;

          if (vegetables.isEmpty) {
            return const Center(
              child: Text('કોઈ શાકભાજી ઉપલબ્ધ નથી.'),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: vegetables.length,
            itemBuilder: (context, index) {
              final doc = vegetables[index];
              final data = doc.data();

              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: data['imageUrl'] != null &&
                          data['imageUrl']
                              .toString()
                              .isNotEmpty
                      ? Image.network(
                          data['imageUrl'],
                          width: 50,
                          height: 50,
                          fit: BoxFit.cover,
                          errorBuilder: (
                            context,
                            error,
                            stackTrace,
                          ) {
                            return const Icon(
                              Icons.eco,
                              size: 35,
                            );
                          },
                        )
                      : const Icon(
                          Icons.eco,
                          size: 35,
                        ),
                  title: Text(
                    data['gu'] ?? data['en'] ?? '',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    '250g: ₹${data['price250'] ?? 0} | '
                    '500g: ₹${data['price500'] ?? 0} | '
                    '1kg: ₹${data['price1kg'] ?? 0}',
                  ),
                  trailing: Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    IconButton(
      icon: const Icon(
        Icons.edit,
        color: Colors.blue,
      ),
      onPressed: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) =>
                EditVegetablePage(doc: doc),
          ),
        );
      },
    ),
    IconButton(
      icon: const Icon(
        Icons.delete,
        color: Colors.red,
      ),
      onPressed: () {
        deleteVegetable(context, doc);
      },
    ),
  ],
),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class EditVegetablePage extends StatefulWidget {
  final DocumentSnapshot<Map<String, dynamic>> doc;

  const EditVegetablePage({
    super.key,
    required this.doc,
  });

  @override
  State<EditVegetablePage> createState() =>
      _EditVegetablePageState();
}

class _EditVegetablePageState
    extends State<EditVegetablePage> {
  final guController = TextEditingController();
  final hiController = TextEditingController();
  final enController = TextEditingController();
  final price250Controller = TextEditingController();
  final price500Controller = TextEditingController();
  final price1kgController = TextEditingController();
  final categoryController = TextEditingController();

  XFile? selectedImage;
  late String imageUrl;
  bool uploading = false;

  @override
  void initState() {
    super.initState();

    final data = widget.doc.data()!;

    guController.text = data['gu'] ?? '';
    hiController.text = data['hi'] ?? '';
    enController.text = data['en'] ?? '';
    price250Controller.text =
        (data['price250'] ?? '').toString();
    price500Controller.text =
        (data['price500'] ?? '').toString();
    price1kgController.text =
        (data['price1kg'] ?? '').toString();
    categoryController.text = data['category'] ?? '';
    imageUrl = data['imageUrl'] ?? '';
  }

  @override
  void dispose() {
    guController.dispose();
    hiController.dispose();
    enController.dispose();
    price250Controller.dispose();
    price500Controller.dispose();
    price1kgController.dispose();
    categoryController.dispose();
    super.dispose();
  }

  Future<void> saveChanges() async {
    if (guController.text.trim().isEmpty ||
        hiController.text.trim().isEmpty ||
        enController.text.trim().isEmpty ||
        price250Controller.text.trim().isEmpty ||
        price500Controller.text.trim().isEmpty ||
        price1kgController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('બધી માહિતી ભરો.'),
        ),
      );
      return;
    }

    final price250 =
        int.tryParse(price250Controller.text.trim());
    final price500 =
        int.tryParse(price500Controller.text.trim());
    final price1kg =
        int.tryParse(price1kgController.text.trim());

    if (price250 == null ||
        price250 <= 0 ||
        price500 == null ||
        price500 <= 0 ||
        price1kg == null ||
        price1kg <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ત્રણેય ભાવ યોગ્ય રીતે લખો.'),
        ),
      );
      return;
    }

    setState(() {
      uploading = true;
    });

    try {
      String? updatedImageUrl = imageUrl;

      if (selectedImage != null) {
        updatedImageUrl =
            await uploadVegetableImage(selectedImage!);
      }

      await adminFirestore
          .collection('vegetables')
          .doc(widget.doc.id)
          .update({
        'gu': guController.text.trim(),
        'hi': hiController.text.trim(),
        'en': enController.text.trim(),
        'price250': price250,
        'price500': price500,
        'price1kg': price1kg,
        'price': price1kg,
        'category': categoryController.text.trim(),
        'imageUrl': updatedImageUrl,
      });

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('શાકભાજીની માહિતી અપડેટ થઈ ગઈ!'),
        ),
      );

      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ભૂલ: $e')),
      );
    } finally {
      if (mounted) {
        setState(() {
          uploading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('શાકભાજી એડિટ કરો'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            if (selectedImage != null)
              Image.file(
                File(selectedImage!.path),
                height: 120,
              )
            else if (imageUrl.isNotEmpty)
              Image.network(
                imageUrl,
                height: 120,
                errorBuilder: (context, error, stackTrace) =>
                    const Icon(Icons.eco, size: 50),
              )
            else
              const Icon(Icons.eco, size: 50),

            const SizedBox(height: 12),

            ElevatedButton.icon(
              onPressed: uploading
                  ? null
                  : () async {
                      final image = await pickVegetableImage();

                      if (image != null && mounted) {
                        setState(() {
                          selectedImage = image;
                        });
                      }
                    },
              icon: const Icon(Icons.photo),
              label: const Text('નવો ફોટો પસંદ કરો'),
            ),

            const SizedBox(height: 12),

            TextField(
              controller: guController,
              decoration: const InputDecoration(
                labelText: 'ગુજરાતી નામ',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),

            TextField(
              controller: hiController,
              decoration: const InputDecoration(
                labelText: 'हिंदी नाम',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),

            TextField(
              controller: enController,
              decoration: const InputDecoration(
                labelText: 'English Name',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),

            TextField(
              controller: price250Controller,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '250 ગ્રામનો ભાવ (₹)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),

            TextField(
              controller: price500Controller,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '500 ગ્રામનો ભાવ (₹)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),

            TextField(
              controller: price1kgController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '1 કિલોનો ભાવ (₹)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),

            
DropdownButtonFormField<String>(
  initialValue: [
    'પાંદડાવાળા શાક',
    'મૂળવાળા શાક',
    'કંદવાળા શાક',
    'ફળવાળા શાક',
    'ફૂલવાળા શાક',
    'મસાલાવાળા શાક',
    'અન્ય',
  ].contains(categoryController.text)
      ? categoryController.text
      : null,
  decoration: const InputDecoration(
    labelText: 'શાકભાજીનો પ્રકાર પસંદ કરો',
    border: OutlineInputBorder(),
  ),
  items: const [
    DropdownMenuItem(
      value: 'પાંદડાવાળા શાક',
      child: Text('પાંદડાવાળા શાક'),
    ),
    DropdownMenuItem(
      value: 'મૂળવાળા શાક',
      child: Text('મૂળવાળા શાક'),
    ),
    DropdownMenuItem(
      value: 'કંદવાળા શાક',
      child: Text('કંદવાળા શાક'),
    ),
    DropdownMenuItem(
      value: 'ફળવાળા શાક',
      child: Text('ફળવાળા શાક'),
    ),
    DropdownMenuItem(
      value: 'ફૂલવાળા શાક',
      child: Text('ફૂલવાળા શાક'),
    ),
    DropdownMenuItem(
      value: 'મસાલાવાળા શાક',
      child: Text('મસાલાવાળા શાક'),
    ),
    DropdownMenuItem(
      value: 'અન્ય',
      child: Text('અન્ય'),
    ),
  ],
  onChanged: (value) {
    categoryController.text = value ?? '';
  },
),
            

            const SizedBox(height: 20),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: uploading ? null : saveChanges,
                child: Text(
                  uploading
                      ? 'અપડેટ થઈ રહ્યું છે...'
                      : 'ફેરફાર સેવ કરો',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


