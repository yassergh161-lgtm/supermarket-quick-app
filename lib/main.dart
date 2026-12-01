import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:mobile_scanner/mobile_scanner.dart';

const appTitle = 'هایپر مارکت بهاران';
const appPassword = 'Ss@#76310075';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await AppDb.instance.database;
  runApp(BaharanApp(db: db));
}

class AppDb {
  AppDb._();
  static final instance = AppDb._();
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    _db = await openDatabase(
      p.join(dir, 'baharan_products.db'),
      version: 1,
      onCreate: (db, version) async {
        await db.execute(
          '''CREATE TABLE products(id INTEGER PRIMARY KEY AUTOINCREMENT, barcode TEXT UNIQUE, name TEXT NOT NULL, price INTEGER NOT NULL, deleted INTEGER NOT NULL DEFAULT 0)''',
        );
      },
    );
    return _db!;
  }
}

class Product {
  final int? id;
  final String barcode;
  final String name;
  final int price;

  const Product({this.id, required this.barcode, required this.name, required this.price});

  factory Product.fromMap(Map<String, Object?> m) => Product(
        id: m['id'] as int,
        barcode: (m['barcode'] ?? '') as String,
        name: m['name'] as String,
        price: m['price'] as int,
      );

  Map<String, Object?> toMap() => {
        'barcode': barcode.trim().isEmpty ? null : barcode.trim(),
        'name': name.trim(),
        'price': price,
      };
}

class BaharanApp extends StatelessWidget {
  final Database db;
  const BaharanApp({super.key, required this.db});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: appTitle,
        theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
        home: LoginPage(db: db),
      );
}

class LoginPage extends StatefulWidget {
  final Database db;
  const LoginPage({super.key, required this.db});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final pass = TextEditingController();
  bool obscure = true;
  String? error;

  @override
  void dispose() {
    pass.dispose();
    super.dispose();
  }

  void enter() {
    if (pass.text == appPassword) {
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => HomePage(db: widget.db)));
    } else {
      setState(() => error = 'رمز ورود صحیح نیست');
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.storefront, size: 76, color: Colors.teal),
                  const SizedBox(height: 16),
                  Text(appTitle, style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 30),
                  TextField(
                    controller: pass,
                    obscureText: obscure,
                    onSubmitted: (_) => enter(),
                    decoration: InputDecoration(
                      labelText: 'رمز ورود',
                      border: const OutlineInputBorder(),
                      errorText: error,
                      suffixIcon: IconButton(
                        icon: Icon(obscure ? Icons.visibility : Icons.visibility_off),
                        onPressed: () => setState(() => obscure = !obscure),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(width: double.infinity, child: FilledButton(onPressed: enter, child: const Text('ورود به برنامه'))),
                ],
              ),
            ),
          ),
        ),
      );
}

class CartLine {
  final Product product;
  int quantity;
  CartLine(this.product, {this.quantity = 1});
}

class HomePage extends StatefulWidget {
  final Database db;
  const HomePage({super.key, required this.db});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  String search = '';
  final List<CartLine> cart = [];
  Product? selected;
  int saleQty = 1;

  Future<List<Product>> getProducts() async {
    final rows = await widget.db.query('products', where: 'deleted=0', orderBy: 'name COLLATE NOCASE');
    return rows.map(Product.fromMap).toList();
  }

  String money(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

  void message(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> scan() async {
    final code = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const ScanPage()));
    if (!mounted || code == null || code.isEmpty) return;
    await handleBarcode(code);
  }

  Future<void> handleBarcode(String code) async {
    final rows = await widget.db.query('products', where: 'barcode=? AND deleted=0', whereArgs: [code], limit: 1);
    if (rows.isNotEmpty) {
      final item = Product.fromMap(rows.first);
      if (tab == 0) {
        setState(() => selected = item);
      } else if (tab == 2) {
        await editProduct(item);
      } else {
        addCart(item);
      }
      return;
    }
    final created = await editProduct(null, code, tab == 0 || tab == 1);
    if (created != null && mounted) {
      if (tab == 0) {
        setState(() => selected = created);
      } else if (tab == 1) {
        addCart(created);
      }
    }
  }

  Future<Product?> editProduct([Product? old, String? scanned, bool addAfterSave = false]) async {
    final name = TextEditingController(text: old?.name ?? '');
    final barcode = TextEditingController(text: old?.barcode ?? scanned ?? '');
    final price = TextEditingController(text: old?.price.toString() ?? '');
    final key = GlobalKey<FormState>();
    Product? saved;

    try {
      final ok = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(old == null ? 'ثبت کالای جدید' : 'ویرایش کالا'),
            content: Form(
              key: key,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextFormField(
                    controller: name,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'نام کالا'),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'نام کالا را وارد کنید' : null,
                  ),
                  TextFormField(controller: barcode, decoration: const InputDecoration(labelText: 'بارکد (اختیاری)')),
                  TextFormField(
                    controller: price,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'قیمت فروش به تومان'),
                    validator: (v) {
                      final n = int.tryParse((v ?? '').replaceAll(',', '').trim());
                      return n == null || n < 0 ? 'قیمت معتبر وارد کنید' : null;
                    },
                  ),
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
              FilledButton(
                onPressed: () {
                  if (key.currentState!.validate()) Navigator.pop(ctx, true);
                },
                child: const Text('ذخیره'),
              ),
            ],
          ),
        ),
      );

      if (ok != true) return null;
      final values = Product(
        barcode: barcode.text.trim(),
        name: name.text.trim(),
        price: int.parse(price.text.replaceAll(',', '').trim()),
      ).toMap();

      int id;
      if (old == null) {
        id = await widget.db.insert('products', values);
      } else {
        id = old.id!;
        await widget.db.update('products', values, where: 'id=?', whereArgs: [id]);
      }
      final rows = await widget.db.query('products', where: 'id=?', whereArgs: [id], limit: 1);
      saved = Product.fromMap(rows.first);
      if (mounted) {
        setState(() {});
        message('کالا با موفقیت ذخیره شد');
      }
    } on DatabaseException {
      if (mounted) message('این بارکد قبلاً ثبت شده است.');
    } finally {
      name.dispose();
      barcode.dispose();
      price.dispose();
    }
    return saved;
  }

  void addCart(Product product) {
    setState(() {
      final i = cart.indexWhere((x) => x.product.id == product.id);
      if (i >= 0) {
        cart[i].quantity++;
      } else {
        cart.add(CartLine(product));
      }
    });
    message('به فاکتور اضافه شد');
  }

  void addSelected() {
    if (selected == null) return;
    setState(() {
      final i = cart.indexWhere((x) => x.product.id == selected!.id);
      if (i >= 0) {
        cart[i].quantity += saleQty;
      } else {
        cart.add(CartLine(selected!, quantity: saleQty));
      }
      selected = null;
      saleQty = 1;
    });
    message('کالا به فاکتور اضافه شد');
  }

  Future<void> deleteProduct(Product x) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف کالا'),
        content: Text('«${x.name}» حذف شود؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    );
    if (yes == true) {
      await widget.db.update('products', {'deleted': 1}, where: 'id=?', whereArgs: [x.id]);
      setState(() {});
    }
  }

  int get total => cart.fold(0, (s, x) => s + x.product.price * x.quantity);

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text(appTitle),
            actions: [IconButton(onPressed: scan, tooltip: 'اسکن بارکد', icon: const Icon(Icons.qr_code_scanner))],
          ),
          body: tab == 0 ? salesView() : tab == 1 ? invoiceView() : productsView(),
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (v) => setState(() {
              tab = v;
              search = '';
              selected = null;
            }),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.point_of_sale_outlined), selectedIcon: Icon(Icons.point_of_sale), label: 'فروش'),
              NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt), label: 'فاکتور'),
              NavigationDestination(icon: Icon(Icons.inventory_2_outlined), selectedIcon: Icon(Icons.inventory), label: 'ثبت کالا'),
            ],
          ),
        ),
      );

  Widget searchBox() => Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          textDirection: TextDirection.rtl,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: 'جستجوی نام یا بارکد',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(onPressed: scan, icon: const Icon(Icons.qr_code_scanner)),
          ),
          onChanged: (v) => setState(() => search = v.trim()),
        ),
      );

  Widget salesView() => Column(children: [
        searchBox(),
        Expanded(
          child: FutureBuilder<List<Product>>(
            future: getProducts(),
            builder: (ctx, s) {
              if (!s.hasData) return const Center(child: CircularProgressIndicator());
              final list = s.data!.where((x) => x.name.contains(search) || x.barcode.contains(search)).toList();
              if (list.isEmpty) return const Center(child: Text('کالایی پیدا نشد'));
              return ListView.builder(
                itemCount: list.length,
                itemBuilder: (ctx, i) {
                  final x = list[i];
                  return ListTile(
                    title: Text(x.name),
                    subtitle: Text('${money(x.price)} تومان'),
                    onTap: () => setState(() => selected = x),
                    trailing: selected?.id == x.id ? const Icon(Icons.check_circle, color: Colors.teal) : null,
                  );
                },
              );
            },
          ),
        ),
        if (selected != null)
          Card(
            margin: const EdgeInsets.all(12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                Text(selected!.name, style: Theme.of(context).textTheme.titleMedium),
                Text('${money(selected!.price)} تومان'),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      onPressed: () => setState(() => saleQty = saleQty > 1 ? saleQty - 1 : 1),
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    SizedBox(
                      width: 65,
                      child: TextFormField(
                        key: ValueKey<int>(saleQty),
                        initialValue: '$saleQty',
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        onChanged: (v) {
                          final value = int.tryParse(v);
                          if (value != null) saleQty = value.clamp(1, 999999);
                        },
                      ),
                    ),
                    IconButton(
                      onPressed: () => setState(() => saleQty++),
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
                FilledButton.icon(onPressed: addSelected, icon: const Icon(Icons.add_shopping_cart), label: const Text('افزودن به فاکتور')),
              ]),
            ),
          ),
      ]);

  Widget invoiceView() => Column(children: [
        Expanded(
          child: cart.isEmpty
              ? const Center(child: Text('فاکتور موقت خالی است'))
              : ListView.builder(
                  itemCount: cart.length,
                  itemBuilder: (ctx, i) {
                    final line = cart[i];
                    return Card(
                      child: ListTile(
                        title: Text(line.product.name),
                        subtitle: Text('${money(line.product.price)} × ${line.quantity} = ${money(line.product.price * line.quantity)} تومان'),
                        leading: IconButton(
                          onPressed: () => setState(() => line.quantity > 1 ? line.quantity-- : cart.removeAt(i)),
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(onPressed: () => setState(() => line.quantity++), icon: const Icon(Icons.add_circle_outline)),
                          IconButton(onPressed: () => setState(() => cart.removeAt(i)), icon: const Icon(Icons.delete_outline)),
                        ]),
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Text('جمع کل: ${money(total)} تومان', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: cart.isEmpty ? null : () => setState(() => cart.clear()),
              icon: const Icon(Icons.delete_sweep),
              label: const Text('پاک کردن فاکتور'),
            ),
            const Text('فاکتور موقت است و سابقه فروش ذخیره نمی‌شود.', style: TextStyle(fontSize: 12)),
          ]),
        ),
      ]);

  Widget productsView() => Column(children: [
        searchBox(),
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: FilledButton.icon(onPressed: () => editProduct(), icon: const Icon(Icons.add), label: const Text('ثبت کالای جدید')),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Product>>(
            future: getProducts(),
            builder: (ctx, s) {
              if (!s.hasData) return const Center(child: CircularProgressIndicator());
              final list = s.data!.where((x) => x.name.contains(search) || x.barcode.contains(search)).toList();
              if (list.isEmpty) return const Center(child: Text('کالایی ثبت نشده است'));
              return ListView.builder(
                itemCount: list.length,
                itemBuilder: (ctx, i) {
                  final x = list[i];
                  return ListTile(
                    title: Text(x.name),
                    subtitle: Text('${x.barcode.isEmpty ? 'بدون بارکد' : x.barcode} • ${money(x.price)} تومان'),
                    onTap: () => editProduct(x),
                    trailing: PopupMenuButton<String>(
                      onSelected: (v) {
                        if (v == 'edit') editProduct(x);
                        if (v == 'delete') deleteProduct(x);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'edit', child: Text('ویرایش')),
                        PopupMenuItem(value: 'delete', child: Text('حذف')),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ]);
}

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  bool done = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('اسکن بارکد')),
        body: MobileScanner(
          onDetect: (capture) {
            if (done) return;
            for (final b in capture.barcodes) {
              final code = b.rawValue;
              if (code != null && code.trim().isNotEmpty) {
                done = true;
                Navigator.pop(context, code.trim());
                break;
              }
            }
          },
        ),
      );
}
