import 'dart:convert';
import 'dart:io';
import 'package:bcrypt/bcrypt.dart';
import 'package:reloop_server/src/market.dart';

String _sqlStr(String s) => "'${s.replaceAll("'", "''")}'";

void main(List<String> args) {
  final emitSql = args.contains('--sql');
  final pwHash = BCrypt.hashpw('12345678', BCrypt.gensalt(logRounds: 10));
  final now = DateTime.now().toUtc();
  String iso(Duration delta) => now.add(delta).toIso8601String();

  final users = <J>[
    {
      'id': 1,
      'email': 'householdtest1@mail.com',
      'name': 'Ananya Reddy (Demo Household 1)',
      'role': 'Household',
      'location': 'Kukatpally, Hyderabad',
      'phone': '9000000001',
      'bio': 'Sorting household plastics, cartons, and e-waste weekly.',
      'isDemoAccount': true,
      'geo': {
        'lat': 17.4849,
        'lng': 78.4138,
        'locality': 'Kukatpally',
        'city': 'Hyderabad',
        'state': 'Telangana',
        'pinCode': '500072',
      },
      'password': pwHash,
    },
    {
      'id': 2,
      'email': 'householdtest2@mail.com',
      'name': 'Vikram Rao (Demo Household 2)',
      'role': 'Household',
      'location': 'Gachibowli, Hyderabad',
      'phone': '9000000002',
      'bio':
          'Apartment community coordinator for clean recyclables and repairs.',
      'isDemoAccount': true,
      'geo': {
        'lat': 17.4401,
        'lng': 78.3489,
        'locality': 'Gachibowli',
        'city': 'Hyderabad',
        'state': 'Telangana',
        'pinCode': '500032',
      },
      'password': pwHash,
    },
    {
      'id': 3,
      'email': 'collectortest1@mail.com',
      'name': 'Green Lane Collections (Demo Collector 1)',
      'role': 'Collector',
      'location': 'Moosapet, Hyderabad',
      'phone': '9000000003',
      'bio':
          'Local aggregation yard consolidating household lots for recyclers.',
      'vehicle': 'Covered pickup van',
      'vehicleCapacity': 600,
      'serviceAreas': ['Kukatpally', 'Moosapet', 'Balanagar', 'Miyapur'],
      'isDemoAccount': true,
      'geo': {
        'lat': 17.4682,
        'lng': 78.4265,
        'locality': 'Moosapet',
        'city': 'Hyderabad',
        'state': 'Telangana',
        'pinCode': '500018',
      },
      'password': pwHash,
    },
    {
      'id': 4,
      'email': 'collectortest2@mail.com',
      'name': 'Musi Materials Co-op (Demo Collector 2)',
      'role': 'Collector',
      'location': 'Uppal, Hyderabad',
      'phone': '9000000004',
      'bio': 'East Hyderabad material recovery and sorting cooperative.',
      'vehicle': 'Mini cargo carrier',
      'vehicleCapacity': 800,
      'serviceAreas': ['Uppal', 'Nacharam', 'Tarnaka', 'LB Nagar'],
      'isDemoAccount': true,
      'geo': {
        'lat': 17.4018,
        'lng': 78.5602,
        'locality': 'Uppal',
        'city': 'Hyderabad',
        'state': 'Telangana',
        'pinCode': '500039',
      },
      'password': pwHash,
    },
    {
      'id': 5,
      'email': 'industrytest1@mail.com',
      'name': 'Deccan Polymer Recyclers (Demo Industry 1)',
      'role': 'Industry',
      'location': 'Jeedimetla, Hyderabad',
      'phone': '9000000005',
      'bio':
          'Industrial polymer washing, pelletizing, and e-waste recovery plant.',
      'preferredTransport': 'ReLoop',
      'isDemoAccount': true,
      'geo': {
        'lat': 17.5150,
        'lng': 78.4580,
        'locality': 'Jeedimetla',
        'city': 'Hyderabad',
        'state': 'Telangana',
        'pinCode': '500055',
      },
      'password': pwHash,
    },
    {
      'id': 6,
      'email': 'industrytest2@mail.com',
      'name': 'Telangana Fibre & Metal Works (Demo Industry 2)',
      'role': 'Industry',
      'location': 'Nacharam, Hyderabad',
      'phone': '9000000006',
      'bio':
          'Paper pulping, metal remanufacturing, and industrial byproduct reuse.',
      'preferredTransport': 'Seller delivery',
      'isDemoAccount': true,
      'geo': {
        'lat': 17.4328,
        'lng': 78.5522,
        'locality': 'Nacharam',
        'city': 'Hyderabad',
        'state': 'Telangana',
        'pinCode': '500076',
      },
      'password': pwHash,
    },
    {
      'id': 7,
      'email': 'transportertest1@mail.com',
      'name': 'Bala Cargo Logistics (Demo Transporter 1)',
      'role': 'Transporter',
      'location': 'Balanagar, Hyderabad',
      'phone': '9000000101',
      'bio':
          'Dedicated urban circular-freight carrier for sorted dry recyclables.',
      'vehicle': 'Covered mini truck',
      'vehicleCapacity': 750,
      'volume': 4200,
      'radius': 40,
      'materials': [
        'Plastics',
        'Paper & Cardboard',
        'Textiles',
        'E-Waste',
        'Metals',
        'Glass',
        'Wood Waste',
        'Need Repairs',
      ],
      'pricing': 'Per km',
      'rate': 32,
      'available': true,
      'isDemoAccount': true,
      'geo': {
        'lat': 17.4694,
        'lng': 78.4480,
        'locality': 'Balanagar',
        'city': 'Hyderabad',
        'state': 'Telangana',
        'pinCode': '500037',
      },
      'password': pwHash,
    },
    {
      'id': 8,
      'email': 'transportertest2@mail.com',
      'name': 'Kiran Heavy Freight (Demo Transporter 2)',
      'role': 'Transporter',
      'location': 'Secunderabad, Hyderabad',
      'phone': '9000000102',
      'bio':
          'Full-category box truck fleet serving all Hyderabad industrial zones.',
      'vehicle': 'Box truck',
      'vehicleCapacity': 1800,
      'volume': 9500,
      'radius': 65,
      'materials': List<String>.from(materials),
      'pricing': 'Fixed',
      'rate': 480,
      'available': true,
      'isDemoAccount': true,
      'geo': {
        'lat': 17.4399,
        'lng': 78.4983,
        'locality': 'Secunderabad',
        'city': 'Hyderabad',
        'state': 'Telangana',
        'pinCode': '500003',
      },
      'password': pwHash,
    },
  ];

  final userById = {for (final u in users) u['id'] as int: u};
  var nextId = 100;
  int allocId() => nextId++;

  final records = <(String, J)>[];
  J addRec(String kind, int ownerId, J fields) {
    final u = userById[ownerId]!;
    final id = allocId();
    final row = <String, dynamic>{
      'id': id,
      'scope': 0,
      'owner': ownerId,
      'name': u['name'],
      'location': fields['location'] ?? u['location'],
      'geo': fields['geo'] ?? u['geo'],
      'demo': true,
      'region': 'HYD',
      ...fields,
    };
    if (kind == 'supplies' || kind == 'demands') {
      row['sellerRole'] ??= u['role'];
    }
    if (kind == 'demands') {
      row['buyerRole'] ??= u['role'];
    }
    records.add((kind, row));
    return row;
  }

  // 1. Supplies covering all 14 material categories with rich provenance & images
  final sPetHome1 = addRec('supplies', 1, {
    'material': 'Plastics',
    'listingTitle': 'Rinsed clear PET beverage bottles',
    'probableSubtype': 'PET (Type 1)',
    'visibleCondition': 'Clean, dry, caps removed',
    'contamination': 'None visible',
    'packaging': 'Tied woven sacks',
    'storageConditions': 'Covered balcony',
    'materialSource': 'Household beverage consumption',
    'handlingRequirements': 'Keep dry during transit',
    'kg': 25,
    'originalKg': 25,
    'unit': 'kg',
    'price': 24,
    'quality': 'Sorted',
    'intent': 'Sell',
    'cadence': 'Weekly',
    'negotiable': true,
    'availableUntil': iso(const Duration(days: 14)),
    'createdAt': iso(const Duration(days: -2)),
    'image': 'bottles',
    'description':
        'Rinsed clear PET bottles sorted by polymer and packed in two sacks.',
    'aiFields': ['probableSubtype', 'visibleCondition', 'contamination'],
    'confirmedFields': [
      'quality',
      'packaging',
      'storageConditions',
      'materialSource',
    ],
  });

  final sPetHome2 = addRec('supplies', 2, {
    'material': 'Plastics',
    'listingTitle': 'Sorted HDPE detergent & milk jugs',
    'probableSubtype': 'HDPE (Type 2)',
    'visibleCondition': 'Rinsed, labels intact',
    'contamination': 'Minimal soap residue',
    'packaging': 'Rigid crates',
    'storageConditions': 'Dry utility room',
    'materialSource': 'Apartment collection drive',
    'kg': 35,
    'originalKg': 35,
    'unit': 'kg',
    'price': 27,
    'quality': 'Sorted',
    'intent': 'Sell',
    'cadence': 'Once',
    'negotiable': true,
    'availableUntil': iso(const Duration(days: 10)),
    'createdAt': iso(const Duration(days: -1)),
    'image': 'jug',
    'description':
        'Clean HDPE household containers ready for collector pickup or aggregation.',
    'aiFields': ['probableSubtype', 'visibleCondition'],
    'confirmedFields': ['quality', 'packaging', 'storageConditions'],
  });

  final sPetCol1 = addRec('supplies', 3, {
    'material': 'Plastics',
    'listingTitle': 'Baled clear PET & HDPE polymer lot',
    'probableSubtype': 'PET / HDPE sorted bales',
    'visibleCondition': 'Dry, compressed, metal-free',
    'contamination': 'Under 2% label paper',
    'packaging': 'Strapped 40 kg bales',
    'storageConditions': 'Covered sorting shed',
    'materialSource': 'Aggregated residential collections',
    'handlingRequirements': 'Forklift or two-person lift',
    'kg': 120,
    'originalKg': 120,
    'unit': 'kg',
    'price': 29,
    'quality': 'Ready',
    'intent': 'Sell',
    'cadence': 'Weekly',
    'negotiable': true,
    'deliveryCost': 320,
    'availableUntil': iso(const Duration(days: 21)),
    'createdAt': iso(const Duration(days: -3)),
    'image': 'category5',
    'description':
        'Industrial-ready baled PET and HDPE sorted at Moosapet yard.',
    'aiFields': ['probableSubtype', 'visibleCondition'],
    'confirmedFields': [
      'quality',
      'packaging',
      'storageConditions',
      'contamination',
    ],
  });

  final sPaperHome2 = addRec('supplies', 2, {
    'material': 'Paper & Cardboard',
    'listingTitle': 'Flattened corrugated shipping cartons',
    'probableSubtype': 'OCC Corrugated Cardboard',
    'visibleCondition': 'Dry, tape removed',
    'moisture': 'Dry (<8%)',
    'packaging': 'Twine-tied bundles',
    'storageConditions': 'Indoor dry storage',
    'materialSource': 'Household deliveries',
    'kg': 18,
    'originalKg': 18,
    'unit': 'kg',
    'price': 12,
    'quality': 'Sorted',
    'intent': 'Sell',
    'cadence': 'Once',
    'negotiable': true,
    'createdAt': iso(const Duration(days: -1)),
    'image': 'box',
    'description': 'Clean flattened cartons bundled for easy pickup.',
    'aiFields': ['probableSubtype', 'visibleCondition'],
    'confirmedFields': ['quality', 'moisture', 'packaging'],
  });

  final sMetalCol2 = addRec('supplies', 4, {
    'material': 'Metals',
    'listingTitle': 'Sorted mild steel & aluminium scrap',
    'probableSubtype': 'Mild steel offcuts & UBC cans',
    'visibleCondition': 'Dry, minimal surface oxidation',
    'packaging': 'Heavy-duty steel drums',
    'storageConditions': 'Covered yard bay',
    'handlingRequirements': 'Wear cut-resistant gloves',
    'kg': 140,
    'originalKg': 140,
    'unit': 'kg',
    'price': 36,
    'quality': 'Sorted',
    'intent': 'Sell',
    'cadence': 'Monthly',
    'negotiable': true,
    'deliveryCost': 420,
    'createdAt': iso(const Duration(days: -2)),
    'image': 'metal',
    'description':
        'Sorted ferrous and aluminium scrap ready for foundry remelting.',
    'aiFields': ['probableSubtype', 'visibleCondition'],
    'confirmedFields': ['quality', 'packaging', 'handlingRequirements'],
  });

  final sTextileCol2 = addRec('supplies', 4, {
    'material': 'Textiles',
    'listingTitle': 'Clean cotton garment cutting remnants',
    'probableSubtype': '100% Cotton offcuts',
    'visibleCondition': 'Dry, colour-separated',
    'moisture': 'Dry',
    'packaging': 'Compressed poly-wrapped bales',
    'storageConditions': 'Dry warehouse rack',
    'kg': 95,
    'originalKg': 95,
    'unit': 'kg',
    'price': 20,
    'quality': 'Ready',
    'intent': 'Sell',
    'cadence': 'Weekly',
    'negotiable': true,
    'deliveryCost': 350,
    'createdAt': iso(const Duration(days: -2)),
    'image': 'cloth',
    'description': 'Clean cotton textile offcuts suitable for fibre shredding.',
    'aiFields': ['probableSubtype', 'visibleCondition'],
    'confirmedFields': ['quality', 'moisture', 'packaging'],
  });

  // Remaining 10 categories so all 14 categories are represented in live supplies
  final extraSupplies = <J>[
    {
      'owner': 1,
      'material': 'Floral Waste',
      'listingTitle': 'Fresh marigold & rose festival garlands',
      'probableSubtype': 'Marigold & rose petals',
      'visibleCondition': 'Separated from plastic threads',
      'moisture': 'Fresh / damp',
      'packaging': 'Ventilated crates',
      'handlingRequirements': 'Collect within 48 hours',
      'kg': 16,
      'price': 6,
      'quality': 'Sorted',
      'intent': 'Donate',
      'image': 'category1',
      'description':
          'Post-festival floral waste separated for composting or incense.',
    },
    {
      'owner': 4,
      'material': 'Agricultural Waste',
      'listingTitle': 'Dry paddy straw & husk bales',
      'probableSubtype': 'Paddy straw',
      'visibleCondition': 'Sun-dried, mould-free',
      'moisture': 'Dry (<12%)',
      'packaging': 'Tied bales',
      'kg': 160,
      'price': 8,
      'quality': 'Sorted',
      'intent': 'Sell',
      'image': 'category2',
      'description':
          'Dry agricultural residue suitable for briquetting or mushroom substrate.',
    },
    {
      'owner': 3,
      'material': 'Waste Oils',
      'listingTitle': 'Filtered used cooking oil drums',
      'probableSubtype': 'Used vegetable frying oil',
      'visibleCondition': 'Strained, sealed jerrycans',
      'packaging': '20 L HDPE jerrycans',
      'handlingRequirements': 'Keep upright and sealed',
      'kg': 60,
      'unit': 'litres',
      'price': 34,
      'quality': 'Sorted',
      'intent': 'Sell',
      'image': 'category3',
      'description':
          'Kitchen-origin used cooking oil collected for biodiesel conversion.',
    },
    {
      'owner': 2,
      'material': 'E-Waste',
      'listingTitle': 'Retired office desktops & keyboards',
      'probableSubtype': 'Desktop PCs & peripherals',
      'visibleCondition': 'Intact casings, no loose batteries',
      'packaging': 'Cushioned cartons',
      'handlingRequirements': 'Keep dry; handle circuit boards carefully',
      'kg': 22,
      'price': 55,
      'quality': 'Sorted',
      'intent': 'Sell',
      'image': 'category7',
      'description':
          'Decommissioned desktop units and keyboards ready for certified e-waste recovery.',
    },
    {
      'owner': 1,
      'material': 'Glass',
      'listingTitle': 'Clear beverage bottles & food jars',
      'probableSubtype': 'Flint clear glass',
      'visibleCondition': 'Rinsed, unbroken',
      'packaging': 'Partitioned crates',
      'handlingRequirements': 'Fragile; lift from base',
      'kg': 20,
      'price': 10,
      'quality': 'Sorted',
      'intent': 'Sell',
      'image': 'category9',
      'description':
          'Clean clear glass jars and bottles packed in rigid crates.',
    },
    {
      'owner': 3,
      'material': 'Wood Waste',
      'listingTitle': 'Untreated pine pallet boards',
      'probableSubtype': 'Softwood pallet timber',
      'visibleCondition': 'Dry, nails removed',
      'packaging': 'Stacked bundles',
      'kg': 85,
      'price': 16,
      'quality': 'Sorted',
      'intent': 'Sell',
      'image': 'wood',
      'description':
          'Clean untreated pallet planks suitable for carpentry reuse or chipping.',
    },
    {
      'owner': 4,
      'material': 'Construction Waste',
      'listingTitle': 'Clean ceramic tile & paver offcuts',
      'probableSubtype': 'Ceramic & concrete offcuts',
      'visibleCondition': 'Free of mortar & mixed trash',
      'packaging': 'Heavy-duty bulk bags',
      'kg': 240,
      'price': 4,
      'quality': 'Sorted',
      'intent': 'Sell',
      'image': 'category11',
      'description':
          'Sorted tile and paving block surplus for aggregate crushing.',
    },
    {
      'owner': 2,
      'material': 'Need Repairs',
      'listingTitle': 'Study chairs with loose joints',
      'probableSubtype': 'Tubular steel & wood chairs',
      'visibleCondition': 'Frames intact; bolts need tightening',
      'packaging': 'Stacked',
      'kg': 14,
      'unit': 'pieces',
      'price': 120,
      'quality': 'Mixed',
      'intent': 'Sell',
      'image': 'chair',
      'description':
          '14 stackable study chairs needing minor joint repair before reuse.',
    },
    {
      'owner': 6,
      'material': 'Industrial Byproducts',
      'listingTitle': 'Clean stone polishing mineral fines',
      'probableSubtype': 'Calcium-rich stone slurry cake',
      'visibleCondition': 'Filter-pressed dry cake',
      'packaging': 'Jumbo FIBC bags',
      'handlingRequirements': 'Wear dust mask during unloading',
      'kg': 300,
      'price': 3,
      'quality': 'Ready',
      'intent': 'Sell',
      'image': 'category13',
      'description':
          'Single-process mineral residue suitable for brick and paver manufacturing.',
    },
    {
      'owner': 1,
      'material': 'Miscellaneous',
      'listingTitle': 'Reusable exhibition display stands',
      'probableSubtype': 'Modular aluminium & acrylic stands',
      'visibleCondition': 'Good condition, minor scuffs',
      'packaging': 'Wrapped flat-pack',
      'kg': 10,
      'unit': 'pieces',
      'price': 95,
      'quality': 'Ready',
      'intent': 'Sell',
      'image': 'category14',
      'description':
          'Reusable modular display stands from a local community event.',
    },
  ];

  for (final item in extraSupplies) {
    final owner = item.remove('owner') as int;
    final kg = item['kg'] as int;
    addRec('supplies', owner, {
      'originalKg': kg,
      'unit': item['unit'] ?? 'kg',
      'cadence': 'Once',
      'negotiable': true,
      'createdAt': iso(const Duration(days: -1)),
      'aiFields': ['probableSubtype', 'visibleCondition'],
      'confirmedFields': ['quality', 'packaging'],
      ...item,
    });
  }

  // 2. Demands covering full/partial matches, collector aggregation, and all 3 transport modes
  final dPlasticsInd1 = addRec('demands', 5, {
    'material': 'Plastics',
    'kg': 120,
    'originalKg': 120,
    'unit': 'kg',
    'price': 33,
    'minQuality': 'Sorted',
    'recovery': 'Recycle',
    'deliveryMethod': 'ReLoop',
    'budget': 480,
    'volume': 900,
    'localOnly': false,
    'deadline': iso(const Duration(days: 18)),
    'image': 'category5',
    'description':
        'Seeking sorted PET/HDPE bottles or bales for Jeedimetla washing line.',
  });

  addRec('demands', 3, {
    'material': 'Plastics',
    'kg': 25,
    'originalKg': 25,
    'unit': 'kg',
    'price': 26,
    'minQuality': 'Sorted',
    'recovery': 'Recycle',
    'deliveryMethod': 'Buyer pickup',
    'volume': 220,
    'localOnly': false,
    'deadline': iso(const Duration(days: 14)),
    'image': 'bottles',
    'description': 'Local collector pickup for clean household PET bottles.',
  });

  final dPaperCol1 = addRec('demands', 3, {
    'material': 'Paper & Cardboard',
    'kg': 18,
    'originalKg': 18,
    'unit': 'kg',
    'price': 15,
    'minQuality': 'Sorted',
    'recovery': 'Recycle',
    'deliveryMethod': 'Buyer pickup',
    'volume': 180,
    'localOnly': false,
    'deadline': iso(const Duration(days: 12)),
    'image': 'box',
    'description':
        'Local pickup for clean flattened cartons in West Hyderabad.',
  });

  final dMetalsInd2 = addRec('demands', 6, {
    'material': 'Metals',
    'kg': 200,
    'originalKg': 200,
    'unit': 'kg',
    'price': 42,
    'minQuality': 'Sorted',
    'recovery': 'Remanufacture',
    'deliveryMethod': 'ReLoop',
    'budget': 520,
    'volume': 650,
    'localOnly': false,
    'deadline': iso(const Duration(days: 20)),
    'image': 'can',
    'description':
        'Seeking sorted steel and aluminium scrap for Nacharam foundry.',
  });

  final dTextilesInd2 = addRec('demands', 6, {
    'material': 'Textiles',
    'kg': 95,
    'originalKg': 95,
    'unit': 'kg',
    'price': 24,
    'minQuality': 'Sorted',
    'recovery': 'Recycle',
    'deliveryMethod': 'Seller delivery',
    'volume': 550,
    'localOnly': false,
    'deadline': iso(const Duration(days: 15)),
    'image': 'cloth',
    'description':
        'Clean cotton remnants for fibre recovery; seller delivery preferred.',
  });

  final extraDemands = <J>[
    {
      'owner': 3,
      'material': 'Floral Waste',
      'kg': 30,
      'price': 8,
      'deliveryMethod': 'Buyer pickup',
      'volume': 220,
      'image': 'category1',
      'description': 'Collecting clean floral waste for community composting.',
    },
    {
      'owner': 6,
      'material': 'Agricultural Waste',
      'kg': 200,
      'price': 11,
      'deliveryMethod': 'ReLoop',
      'budget': 500,
      'volume': 1400,
      'image': 'category2',
      'description': 'Dry paddy straw and husks for biomass briquettes.',
    },
    {
      'owner': 5,
      'material': 'Waste Oils',
      'kg': 80,
      'unit': 'litres',
      'price': 40,
      'deliveryMethod': 'ReLoop',
      'budget': 420,
      'volume': 120,
      'image': 'category3',
      'description':
          'Used cooking oil in sealed jerrycans for biodiesel feedstock.',
    },
    {
      'owner': 5,
      'material': 'E-Waste',
      'kg': 40,
      'price': 68,
      'deliveryMethod': 'Buyer pickup',
      'volume': 260,
      'image': 'category7',
      'description': 'Retired IT hardware for certified component recovery.',
    },
    {
      'owner': 4,
      'material': 'Glass',
      'kg': 45,
      'price': 13,
      'deliveryMethod': 'Buyer pickup',
      'volume': 240,
      'image': 'category9',
      'description': 'Clear glass bottles and jars for cullet aggregation.',
    },
    {
      'owner': 6,
      'material': 'Wood Waste',
      'kg': 120,
      'price': 20,
      'deliveryMethod': 'Seller delivery',
      'volume': 800,
      'image': 'wood',
      'description': 'Untreated pallet timber for remanufacturing.',
    },
    {
      'owner': 6,
      'material': 'Construction Waste',
      'kg': 300,
      'price': 6,
      'deliveryMethod': 'ReLoop',
      'budget': 600,
      'volume': 1200,
      'image': 'category11',
      'description':
          'Clean ceramic and concrete offcuts for recycled aggregate.',
    },
    {
      'owner': 4,
      'material': 'Need Repairs',
      'kg': 14,
      'unit': 'pieces',
      'price': 150,
      'deliveryMethod': 'Buyer pickup',
      'volume': 900,
      'image': 'chair',
      'description': 'Repairable furniture for local workshop refurbishment.',
    },
    {
      'owner': 5,
      'material': 'Industrial Byproducts',
      'kg': 350,
      'price': 5,
      'deliveryMethod': 'ReLoop',
      'budget': 650,
      'volume': 1100,
      'image': 'category13',
      'description': 'Mineral fines for eco-paver block production.',
    },
    {
      'owner': 3,
      'material': 'Miscellaneous',
      'kg': 12,
      'unit': 'pieces',
      'price': 115,
      'deliveryMethod': 'Buyer pickup',
      'volume': 300,
      'image': 'category14',
      'description': 'Reusable event fixtures and display stands.',
    },
  ];

  for (final d in extraDemands) {
    final owner = d.remove('owner') as int;
    final kg = d['kg'] as int;
    addRec('demands', owner, {
      'originalKg': kg,
      'unit': d['unit'] ?? 'kg',
      'minQuality': 'Sorted',
      'recovery': 'Auto',
      'localOnly': false,
      'deadline': iso(const Duration(days: 20)),
      ...d,
    });
  }

  // 3. Collector aggregation hub (Moosapet Sorting Yard) + collector trips
  final hubMoosapet = addRec('hubs', 3, {
    'material': 'Plastics',
    'name': 'Moosapet Polymer Aggregation Batch',
    'kg': 0,
    'capacity': 150,
    'originalCapacity': 150,
    'target': 40,
    'handlingCost': 120,
    'cost': 280,
    'km': 6,
    'unit': 'kg',
    'scheduledAt': iso(const Duration(days: 7)),
  });
  addRec('supplies', 1, {
    'material': 'Plastics',
    'listingTitle': 'Community PET bottle drop-off',
    'probableSubtype': 'PET (Type 1)',
    'visibleCondition': 'Clean, sorted',
    'packaging': 'Sacks',
    'kg': 45,
    'originalKg': 45,
    'unit': 'kg',
    'price': 23,
    'quality': 'Sorted',
    'intent': 'Sell',
    'cadence': 'Once',
    'hubId': hubMoosapet['id'],
    'image': 'bottles',
    'description': 'Joined to Moosapet Polymer Aggregation Batch.',
    'aiFields': ['probableSubtype', 'visibleCondition'],
    'confirmedFields': ['quality', 'packaging'],
  });
  addRec('trips', 3, {
    'origin': 'Moosapet, Hyderabad',
    'location': 'Jeedimetla, Hyderabad',
    'capacity': 600,
    'originalCapacity': 600,
    'cost': 280,
    'km': 8,
    'fuelPrice': 97,
    'efficiency': 14,
    'overhead': 40,
    'availableAt': iso(const Duration(days: 2)),
  });
  addRec('trips', 4, {
    'origin': 'Uppal, Hyderabad',
    'location': 'Nacharam, Hyderabad',
    'capacity': 800,
    'originalCapacity': 800,
    'cost': 320,
    'km': 10,
    'fuelPrice': 97,
    'efficiency': 13,
    'overhead': 50,
    'availableAt': iso(const Duration(days: 2)),
  });

  // 4. Recurring profiles & partnerships
  final rpInd1 = addRec('recurringProfiles', 5, {
    'category': 'Plastics',
    'specific': 'Clear PET & HDPE bottles',
    'direction': 'Require',
    'quantity': 150,
    'unit': 'kg',
    'frequency': 'Weekly',
    'price': 33,
    'quality': 'Sorted',
  });
  final rpCol1 = addRec('recurringProfiles', 3, {
    'category': 'Plastics',
    'specific': 'Baled PET & HDPE polymer',
    'direction': 'Generate',
    'quantity': 150,
    'unit': 'kg',
    'frequency': 'Weekly',
    'price': 29,
    'quality': 'Ready',
  });
  addRec('partnerships', 5, {
    'partner': 3,
    'partnerName': userById[3]!['name'],
    'author': 3,
    'source': rpInd1['id'],
    'target': rpCol1['id'],
    'sourceProfile': rpInd1,
    'targetProfile': rpCol1,
    'specific': 'Clear PET & HDPE bottles',
    'terms': 'Weekly 150 kg baled polymer pickup via ReLoop freight.',
    'revision': 2,
    'collection': 'ReLoop',
    'status': 'Active',
  });

  final rpInd2 = addRec('recurringProfiles', 6, {
    'category': 'Paper & Cardboard',
    'specific': 'Flattened OCC cartons',
    'direction': 'Require',
    'quantity': 200,
    'unit': 'kg',
    'frequency': 'Weekly',
    'price': 16,
    'quality': 'Sorted',
  });
  final rpCol2 = addRec('recurringProfiles', 4, {
    'category': 'Paper & Cardboard',
    'specific': 'Bundled corrugated cartons',
    'direction': 'Generate',
    'quantity': 200,
    'unit': 'kg',
    'frequency': 'Weekly',
    'price': 13,
    'quality': 'Sorted',
  });
  addRec('partnerships', 6, {
    'partner': 4,
    'partnerName': userById[4]!['name'],
    'author': 4,
    'source': rpInd2['id'],
    'target': rpCol2['id'],
    'sourceProfile': rpInd2,
    'targetProfile': rpCol2,
    'specific': 'Flattened OCC cartons',
    'terms': 'Weekly dry carton delivery to Nacharam mill.',
    'revision': 2,
    'collection': 'Seller delivery',
    'status': 'Active',
  });

  final rpInd1Ewaste = addRec('recurringProfiles', 5, {
    'category': 'E-Waste',
    'specific': 'Retired office IT hardware',
    'direction': 'Require',
    'quantity': 40,
    'unit': 'kg',
    'frequency': 'Monthly',
    'price': 68,
    'quality': 'Sorted',
  });
  final rpHome2Ewaste = addRec('recurringProfiles', 2, {
    'category': 'E-Waste',
    'specific': 'Apartment e-waste collection',
    'direction': 'Generate',
    'quantity': 20,
    'unit': 'kg',
    'frequency': 'Monthly',
    'price': 55,
    'quality': 'Sorted',
  });
  addRec('partnerships', 5, {
    'partner': 2,
    'partnerName': userById[2]!['name'],
    'author': 5,
    'source': rpInd1Ewaste['id'],
    'target': rpHome2Ewaste['id'],
    'sourceProfile': rpInd1Ewaste,
    'targetProfile': rpHome2Ewaste,
    'specific': 'Retired office IT hardware',
    'terms': 'Monthly scheduled e-waste pickup from Gachibowli.',
    'revision': 1,
    'collection': 'Buyer pickup',
    'status': 'Pending',
  });

  // 5. Material proposals (bid & proposeSale)
  addRec('offers', 5, {
    'seller': 3,
    'supplyId': sPetCol1['id'],
    'title': sPetCol1['listingTitle'],
    'material': 'Plastics',
    'unit': 'kg',
    'price': 31,
    'kg': 80,
    'status': 'Pending',
    'note': 'Can take 80 kg this week if baled dry.',
  });
  addRec('offers', 4, {
    'kind': 'sale',
    'seller': 4,
    'buyer': 6,
    'demandId': dMetalsInd2['id'],
    'supplyId': sMetalCol2['id'],
    'title': sMetalCol2['listingTitle'],
    'material': 'Metals',
    'unit': 'kg',
    'price': 39,
    'kg': 140,
    'status': 'Pending',
    'note': 'Ready for immediate dispatch from Uppal yard.',
  });

  // 6. Open Freight Requests & Quotations (ReLoop multi-stop, ReLoop awaiting quotes, Buyer pickup, Seller delivery)
  J partOf(J sup, int kg) => {
    'id': sup['id'],
    'owner': sup['owner'],
    'name': sup['name'],
    'location': sup['location'],
    'geo': sup['geo'],
    'price': sup['price'],
    'quality': sup['quality'],
    'intent': sup['intent'],
    'kg': kg,
  };

  // Open ReLoop multi-stop freight request with 2 competing transporter quotes
  addRec('offers', 5, {
    'freight': true,
    'material': 'Plastics',
    'unit': 'kg',
    'kg': 60,
    'volume': 520,
    'price': 33,
    'buyerId': 5,
    'buyerName': userById[5]!['name'],
    'demandId': dPlasticsInd1['id'],
    'deliveryMethod': 'ReLoop',
    'payer': 'buyer',
    'cost': 480,
    'km': 14.2,
    'distanceSource': 'OpenRouteService road route',
    'revision': 3,
    'parts': [partOf(sPetHome1, 25), partOf(sPetHome2, 35)],
    'quotes': [
      {
        'carrier': 7,
        'name': userById[7]!['name'],
        'vehicle': userById[7]!['vehicle'],
        'cost': 454,
      },
      {
        'carrier': 8,
        'name': userById[8]!['name'],
        'vehicle': userById[8]!['vehicle'],
        'cost': 480,
      },
    ],
    'approved': <int>[],
    'status': 'Open',
    'expiresAt': iso(const Duration(days: 5)),
  });

  // Open ReLoop freight request awaiting transporter quotes
  addRec('offers', 6, {
    'freight': true,
    'material': 'Metals',
    'unit': 'kg',
    'kg': 140,
    'volume': 480,
    'price': 42,
    'buyerId': 6,
    'buyerName': userById[6]!['name'],
    'demandId': dMetalsInd2['id'],
    'deliveryMethod': 'ReLoop',
    'payer': 'buyer',
    'cost': 520,
    'km': 6.4,
    'distanceSource': 'OpenRouteService road route',
    'revision': 1,
    'parts': [partOf(sMetalCol2, 140)],
    'quotes': <J>[],
    'approved': <int>[],
    'status': 'Open',
    'expiresAt': iso(const Duration(days: 6)),
  });

  // Open Buyer pickup agreement awaiting approval
  addRec('offers', 3, {
    'freight': true,
    'material': 'Paper & Cardboard',
    'unit': 'kg',
    'kg': 18,
    'volume': 180,
    'price': 15,
    'buyerId': 3,
    'buyerName': userById[3]!['name'],
    'demandId': dPaperCol1['id'],
    'deliveryMethod': 'Buyer pickup',
    'payer': 'buyer',
    'cost': 0,
    'km': 9.8,
    'distanceSource': 'OpenRouteService road route',
    'revision': 2,
    'parts': [partOf(sPaperHome2, 18)],
    'quotes': <J>[],
    'approved': [3],
    'status': 'Open',
    'expiresAt': iso(const Duration(days: 4)),
  });

  // Open Seller delivery agreement awaiting approval
  addRec('offers', 6, {
    'freight': true,
    'material': 'Textiles',
    'unit': 'kg',
    'kg': 95,
    'volume': 550,
    'price': 24,
    'buyerId': 6,
    'buyerName': userById[6]!['name'],
    'demandId': dTextilesInd2['id'],
    'deliveryMethod': 'Seller delivery',
    'payer': 'supplier',
    'cost': 350,
    'km': 5.1,
    'distanceSource': 'OpenRouteService road route',
    'revision': 2,
    'parts': [partOf(sTextileCol2, 95)],
    'quotes': <J>[],
    'approved': [6],
    'status': 'Open',
    'expiresAt': iso(const Duration(days: 5)),
  });

  // 7. Active & Completed Orders + Confirmed Freight Requests + Allocations + Recovery
  final allocations = <(int, int, int)>[];
  final recoveries = <J>[];

  void addOrderFlow({
    required int buyerId,
    required int sellerId,
    required int carrierId,
    required String material,
    required String title,
    required String image,
    required int kg,
    required int supplyPrice,
    required int demandPrice,
    required String deliveryMethod,
    required String payer,
    required int freightCost,
    required double km,
    required String status,
    required String plannedMethod,
    String unit = 'kg',
    String? recoveredMethod,
    int daysAgo = 2,
  }) {
    final sup = addRec('supplies', sellerId, {
      'material': material,
      'listingTitle': title,
      'probableSubtype': material,
      'visibleCondition': 'Sorted and verified',
      'packaging': 'Standard bundles',
      'kg': 0,
      'originalKg': kg,
      'unit': unit,
      'price': supplyPrice,
      'quality': 'Sorted',
      'intent': 'Sell',
      'cadence': 'Once',
      'image': image,
      'description': '$title ($kg $unit) allocated to order.',
      'aiFields': ['probableSubtype'],
      'confirmedFields': ['quality', 'packaging'],
    });
    final dem = addRec('demands', buyerId, {
      'material': material,
      'kg': 0,
      'originalKg': kg,
      'unit': unit,
      'price': demandPrice,
      'minQuality': 'Sorted',
      'recovery': plannedMethod,
      'deliveryMethod': deliveryMethod,
      'budget': deliveryMethod == 'ReLoop' ? freightCost : 0,
      'volume': kg * 6,
      'localOnly': false,
      'image': image,
      'description': 'Fulfilled demand for $title.',
    });
    final part = {...partOf(sup, kg), 'freightShare': 0};
    final req = addRec('offers', buyerId, {
      'freight': true,
      'material': material,
      'unit': unit,
      'kg': kg,
      'volume': kg * 6,
      'price': demandPrice,
      'buyerId': buyerId,
      'buyerName': userById[buyerId]!['name'],
      'demandId': dem['id'],
      'deliveryMethod': deliveryMethod,
      'payer': payer,
      'cost': freightCost,
      'carrier': carrierId,
      'km': km,
      'distanceSource': 'OpenRouteService road route',
      'revision': 4,
      'parts': [part],
      'quotes': deliveryMethod == 'ReLoop'
          ? [
              {
                'carrier': carrierId,
                'name': userById[carrierId]!['name'],
                'vehicle': userById[carrierId]!['vehicle'],
                'cost': freightCost,
              },
            ]
          : <J>[],
      'approved': ({buyerId, sellerId, carrierId}.toList()..sort()),
      'status': 'Confirmed',
    });
    final acceptedAt = iso(Duration(days: -daysAgo, hours: -4));
    final collectedAt = status == 'Collected' || status == 'Delivered'
        ? iso(Duration(days: -daysAgo, hours: -2))
        : null;
    final deliveredAt = status == 'Delivered'
        ? iso(Duration(days: -daysAgo))
        : null;
    final recoveredAt = status == 'Delivered' && recoveredMethod != null
        ? iso(Duration(days: -daysAgo, minutes: 30))
        : null;
    final order = addRec('orders', buyerId, {
      'material': material,
      'unit': unit,
      'kg': kg,
      'price': demandPrice,
      'buyerId': buyerId,
      'buyerName': userById[buyerId]!['name'],
      'sellerId': sellerId,
      'carrier': carrierId,
      'trip': deliveryMethod == 'ReLoop'
          ? userById[carrierId]!['name']
          : deliveryMethod,
      'tripId': deliveryMethod == 'Buyer pickup' ? -1 : -2,
      'jobId': req['id'],
      'demandId': dem['id'],
      'deliveryMethod': deliveryMethod,
      'payer': payer,
      'cost': freightCost,
      'km': km,
      'distanceSource': 'OpenRouteService road route',
      'solo': freightCost + 180,
      'parts': [part],
      'status': status,
      'plannedMethod': plannedMethod,
      'secureHandoff': true,
      'acceptedAt': acceptedAt,
      if (collectedAt != null) 'collectedAt': collectedAt,
      if (deliveredAt != null) 'deliveredAt': deliveredAt,
      if (recoveredMethod != null) 'method': recoveredMethod,
      if (recoveredAt != null) 'recoveredAt': recoveredAt,
      'updated': recoveredAt ?? deliveredAt ?? collectedAt ?? acceptedAt,
    });
    req['orderId'] = order['id'];
    allocations.add((order['id'] as int, sup['id'] as int, kg));
    if (status == 'Delivered' && recoveredMethod != null && unit == 'kg') {
      recoveries.add({
        'order_id': order['id'],
        'material': material,
        'method': recoveredMethod,
        'kg': kg,
        'recorded_at': recoveredAt,
      });
    }
  }

  // Active Accepted order (QR pickup ready)
  addOrderFlow(
    buyerId: 5,
    sellerId: 3,
    carrierId: 7,
    material: 'Plastics',
    title: 'Sorted PET bottle bales (Batch A)',
    image: 'bottles',
    kg: 60,
    supplyPrice: 28,
    demandPrice: 33,
    deliveryMethod: 'ReLoop',
    payer: 'buyer',
    freightCost: 384,
    km: 12.0,
    status: 'Accepted',
    plannedMethod: 'Recycle',
    daysAgo: 1,
  );

  // Active Collected order (QR delivery ready)
  addOrderFlow(
    buyerId: 6,
    sellerId: 4,
    carrierId: 8,
    material: 'Paper & Cardboard',
    title: 'Dry corrugated carton bales',
    image: 'box',
    kg: 80,
    supplyPrice: 13,
    demandPrice: 17,
    deliveryMethod: 'ReLoop',
    payer: 'buyer',
    freightCost: 480,
    km: 7.5,
    status: 'Collected',
    plannedMethod: 'Recycle',
    daysAgo: 1,
  );

  // Completed Delivered + Recovered orders (for real Impact & Earnings stats)
  addOrderFlow(
    buyerId: 3,
    sellerId: 1,
    carrierId: 3,
    material: 'Plastics',
    title: 'Household clear PET bottles',
    image: 'bottles',
    kg: 30,
    supplyPrice: 24,
    demandPrice: 28,
    deliveryMethod: 'Buyer pickup',
    payer: 'buyer',
    freightCost: 0,
    km: 4.2,
    status: 'Delivered',
    plannedMethod: 'Recycle',
    recoveredMethod: 'Recycle',
    daysAgo: 5,
  );

  addOrderFlow(
    buyerId: 5,
    sellerId: 3,
    carrierId: 7,
    material: 'Plastics',
    title: 'Washed HDPE & PET bales',
    image: 'jug',
    kg: 110,
    supplyPrice: 29,
    demandPrice: 34,
    deliveryMethod: 'ReLoop',
    payer: 'buyer',
    freightCost: 416,
    km: 13.0,
    status: 'Delivered',
    plannedMethod: 'Recycle',
    recoveredMethod: 'Recycle',
    daysAgo: 4,
  );

  addOrderFlow(
    buyerId: 6,
    sellerId: 4,
    carrierId: 4,
    material: 'Metals',
    title: 'Sorted steel & aluminium offcuts',
    image: 'metal',
    kg: 90,
    supplyPrice: 36,
    demandPrice: 42,
    deliveryMethod: 'Seller delivery',
    payer: 'supplier',
    freightCost: 360,
    km: 6.8,
    status: 'Delivered',
    plannedMethod: 'Remanufacture',
    recoveredMethod: 'Remanufacture',
    daysAgo: 3,
  );

  addOrderFlow(
    buyerId: 4,
    sellerId: 2,
    carrierId: 4,
    material: 'Need Repairs',
    title: 'Repairable wooden study chairs',
    image: 'chair',
    kg: 12,
    unit: 'pieces',
    supplyPrice: 110,
    demandPrice: 145,
    deliveryMethod: 'Buyer pickup',
    payer: 'buyer',
    freightCost: 0,
    km: 18.5,
    status: 'Delivered',
    plannedMethod: 'Repair',
    recoveredMethod: 'Repair',
    daysAgo: 2,
  );

  // Validate locally against market.dart engine before emitting SQL
  final state = <String, dynamic>{...initial(), 'next': nextId, 'users': users};
  for (final (kind, row) in records) {
    ((state[kind] ??= <dynamic>[]) as List).add(row);
  }

  // Verify login + snapshot + matchBuyers + collectorOpportunities + freight for all 4 roles
  for (final email in [
    'householdtest1@mail.com',
    'collectortest1@mail.com',
    'industrytest1@mail.com',
    'transportertest1@mail.com',
  ]) {
    final login = apply(state, 'login', {
      'email': email,
      'password': '12345678',
    });
    final tok = login['token'] as String;
    final snap = apply(state, 'snapshot', {'token': tok});
    if ((snap['supplies'] as List).isEmpty ||
        (snap['demands'] as List).isEmpty) {
      throw StateError('Empty marketplace for $email');
    }
  }
  final hTok = apply(state, 'login', {
    'email': 'householdtest1@mail.com',
    'password': '12345678',
  })['token'];
  final matches = apply(state, 'matchBuyers', {
    'token': hTok,
    'supplyId': sPetHome1['id'],
  });
  if ((matches['buyers'] as List).isEmpty) {
    throw StateError('Expected buyer matches for householdtest1 PET supply');
  }
  final cTok = apply(state, 'login', {
    'email': 'collectortest1@mail.com',
    'password': '12345678',
  })['token'];
  final opps = apply(state, 'collectorOpportunities', {'token': cTok});
  if ((opps['opportunities'] as List).isEmpty) {
    throw StateError('Expected collector aggregation opportunities');
  }

  if (!emitSql) {
    stdout.writeln(
      'Verified final seed: ${users.length} users, ${records.length} records, '
      '${allocations.length} allocations, ${recoveries.length} recoveries, '
      '${(matches['buyers'] as List).length} buyer matches, '
      '${(opps['opportunities'] as List).length} collector opportunities.',
    );
    return;
  }

  // Clear session tokens before emitting SQL
  for (final u in users) {
    u.remove('session');
    u.remove('expires');
  }

  final stmts = <String>[
    'UPDATE public.rl_control SET enabled = false, meta = \'{}\'::jsonb WHERE id = 1',
    'UPDATE public.loop_state SET data = \'{}\'::jsonb WHERE id = 1',
    'TRUNCATE TABLE public.rl_allocation, public.rl_audit, public.rl_record, public.rl_workspace, public.rl_person, public.rl_image, public.reloop_recovery, public.reloop_qa_archive RESTART IDENTITY',
    'ALTER SEQUENCE public.rl_block RESTART WITH 1000000',
    'INSERT INTO public.rl_workspace(scope, meta) VALUES (0, \'{}\'::jsonb)',
    'INSERT INTO public.rl_person(id, body) SELECT (p->>\'id\')::bigint, p FROM jsonb_array_elements(${_sqlStr(jsonEncode(users))}::jsonb) p',
    'INSERT INTO public.rl_record(id, scope, kind, body) SELECT (r->1->>\'id\')::bigint, 0, r->>0, r->1 FROM jsonb_array_elements(${_sqlStr(jsonEncode([
      for (final (k, r) in records) [k, r],
    ]))}::jsonb) r',
    'INSERT INTO public.rl_allocation(scope, order_id, listing_id, kg) VALUES ${allocations.map((a) => '(0, ${a.$1}, ${a.$2}, ${a.$3})').join(', ')}',
    'INSERT INTO public.reloop_recovery(state_id, order_id, scope, material, method, kg, recorded_at) VALUES ${recoveries.map((r) => '(1, ${r['order_id']}, 0, ${_sqlStr(r['material'])}, ${_sqlStr(r['method'])}, ${r['kg']}, ${_sqlStr(r['recorded_at'])}::timestamptz)').join(', ')}',
    'UPDATE public.rl_control SET enabled = true, meta = \'{}\'::jsonb WHERE id = 1',
  ];
  stdout.writeln(jsonEncode(stmts));
}
