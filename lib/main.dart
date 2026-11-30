import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:mobile_scanner/mobile_scanner.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await AppDb.instance.database;
  runApp(SupermarketApp(db: db));
}

class AppDb {
  AppDb._();
  static final instance = AppDb._();
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final base = await getDatabasesPath();
    _db = await openDatabase(
      p.join(base, 'supermarket_quick.db'),
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE products(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            barcode TEXT UNIQUE,
            name TEXT NOT NULL,
            price INTEGER NOT NULL,
            deleted INTEGER NOT NULL DEFAULT 0
          )
        ''');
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
  Product({this.id, required this.barcode, required this.name, required this.price});
  factory Product.fromMap(Map<String, Object?> m) => Product(
    id: m['id'] as int,
    barcode: (m['barcode'] ?? '') as String,
    name: m['name'] as String,
    price: m['price'] as int,
  );
  Map<String, Object?> toMap() => {'barcode': barcode.isEmpty ? null : barcode, 'name': name, 'price': price};
}

class SupermarketApp extends StatelessWidget {
  final Database db;
  const SupermarketApp({super.key, required this.db});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'سوپرمارکت',
    theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
    home: HomePage(db: db),
  );
}

class HomePage extends StatefulWidget {
  final Database db;
  const HomePage({super.key, required this.db});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  String query = '';
  final List<CartLine> cart = [];

  Future<List<Product>> get products async {
    final rows = await widget.db.query('products', where: 'deleted=0', orderBy: 'name COLLATE NOCASE');
    return rows.map(Product.fromMap).toList();
  }

  String money(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

  Future<void> editProduct([Product? product, String? scanned]) async {
    final name = TextEditingController(text: product?.name ?? '');
    final barcode = TextEditingController(text: product?.barcode ?? scanned ?? '');
    final price = TextEditingController(text: product?.price.toString() ?? '');
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(product == null ? 'ثبت کالای جدید' : 'ویرایش کالا'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(controller: barcode, decoration: const InputDecoration(labelText: 'بارکد (اختیاری)')),
            TextFormField(controller: name, decoration: const InputDecoration(labelText: 'نام کالا'), validator: (v) => v == null || v.trim().isEmpty ? 'نام کالا را وارد کنید' : null),
            TextFormField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'قیمت به تومان'), validator: (v) => int.tryParse((v ?? '').replaceAll(',', '')) == null ? 'قیمت معتبر وارد کنید' : null),
          ])),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
          FilledButton(onPressed: () { if (formKey.currentState!.validate()) Navigator.pop(ctx, true); }, child: const Text('ذخیره')),
        ],
      ),
    );
    if (ok != true) return;
    final newPrice = int.parse(price.text.replaceAll(',', ''));
    if (product != null && newPrice < product.price) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('تأیید کاهش قیمت'),
          content: const Text('قیمت قبلی بیشتر از قیمت جدید وارد شده است. آیا قیمت جدید را تأیید می‌کنید؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('خیر')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('بله')),
          ],
        ),
      );
      if (confirm != true) return;
    }
    try {
      final values = Product(barcode: barcode.text.trim(), name: name.text.trim(), price: newPrice).toMap();
      if (product == null) {
        await widget.db.insert('products', values);
      } else {
        await widget.db.update('products', values, where: 'id=?', whereArgs: [product.id]);
      }
      if (mounted) { setState(() {}); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اطلاعات کالا ذخیره شد'))); }
    } on DatabaseException {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('این بارکد قبلاً برای کالای دیگری ثبت شده است.')));
    }
  }

  Future<void> scanBarcode() async {
    final result = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const ScanPage()));
    if (result == null || result.isEmpty) return;
    final rows = await widget.db.query('products', where: 'barcode=? AND deleted=0', whereArgs: [result], limit: 1);
    if (rows.isNotEmpty) {
      final item = Product.fromMap(rows.first);
      if (tab == 1) addToCart(item);
      else editProduct(item);
    } else {
      await editProduct(null, result);
    }
  }

  void addToCart(Product product) {
    setState(() {
      final index = cart.indexWhere((e) => e.product.id == product.id);
      if (index >= 0) cart[index].quantity++;
      else cart.add(CartLine(product));
    });
  }

  Future<void> deleteProduct(Product product) async {
    final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('حذف کالا'),
      content: Text('«${product.name}» حذف شود؟'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف'))],
    ));
    if (yes == true) { await widget.db.update('products', {'deleted': 1}, where: 'id=?', whereArgs: [product.id]); setState(() {}); }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('مدیریت سریع سوپرمارکت'), actions: [
        IconButton(tooltip: 'اسکن بارکد', onPressed: scanBarcode, icon: const Icon(Icons.qr_code_scanner)),
      ]),
      body: tab == 0 ? productsView() : invoiceView(),
      floatingActionButton: tab == 0 ? FloatingActionButton.extended(onPressed: () => editProduct(), icon: const Icon(Icons.add), label: const Text('کالای جدید')) : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (v) => setState(() { tab = v; query = ''; }),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.inventory_2_outlined), selectedIcon: Icon(Icons.inventory), label: 'کالاها'),
          NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt), label: 'فاکتور موقت'),
        ],
      ),
    ),
  );

  Widget productsView() => Column(children: [
    Padding(padding: const EdgeInsets.all(12), child: TextField(
      textDirection: TextDirection.rtl,
      decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'جستجوی نام یا بارکد', border: OutlineInputBorder()),
      onChanged: (v) => setState(() => query = v.trim()),
    )),
    Expanded(child: FutureBuilder<List<Product>>(
      future: products,
      builder: (ctx, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final list = snap.data!.where((x) => x.name.contains(query) || x.barcode.contains(query)).toList();
        if (list.isEmpty) return const Center(child: Text('کالایی پیدا نشد'));
        return ListView.builder(itemCount: list.length, itemBuilder: (ctx, i) {
          final x = list[i];
          return ListTile(
            title: Text(x.name),
            subtitle: Text('${x.barcode.isEmpty ? 'بدون بارکد' : x.barcode}  •  ${money(x.price)} تومان'),
            onTap: () => editProduct(x),
            trailing: PopupMenuButton<String>(
              onSelected: (v) { if (v == 'edit') editProduct(x); if (v == 'delete') deleteProduct(x); if (v == 'add') addToCart(x); },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'add', child: Text('افزودن به فاکتور')),
                PopupMenuItem(value: 'edit', child: Text('ویرایش')),
                PopupMenuItem(value: 'delete', child: Text('حذف')),
              ],
            ),
          );
        });
      },
    )),
  ]);

  Widget invoiceView() => Column(children: [
    Expanded(child: cart.isEmpty ? const Center(child: Text('فاکتور موقت خالی است')) : ListView.builder(
      itemCount: cart.length,
      itemBuilder: (ctx, i) {
        final line = cart[i];
        return ListTile(
          title: Text(line.product.name),
          subtitle: Text('${money(line.product.price)} تومان × ${line.quantity} = ${money(line.product.price * line.quantity)} تومان'),
          leading: IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () => setState(() { if (line.quantity > 1) line.quantity--; else cart.removeAt(i); })),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => setState(() => line.quantity++)),
            IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => cart.removeAt(i))),
          ]),
        );
      },
    )),
    Container(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        Text('جمع کل: ${money(cart.fold<int>(0, (s, x) => s + x.product.price * x.quantity))} تومان', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: cart.isEmpty ? null : () => setState(() => cart.clear()), icon: const Icon(Icons.delete_sweep), label: const Text('پاک کردن فاکتور')),
        const Text('این فاکتور موقت است و سابقه فروش ذخیره نمی‌شود.', style: TextStyle(fontSize: 12)),
      ]),
    ),
  ]);
}

class CartLine {
  final Product product;
  int quantity = 1;
  CartLine(this.product);
}

class ScanPage extends StatelessWidget {
  const ScanPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('اسکن بارکد')),
    body: MobileScanner(
      onDetect: (capture) {
        final code = capture.barcodes.firstOrNull?.rawValue;
        if (code != null && code.isNotEmpty) Navigator.pop(context, code);
      },
    ),
  );
}
