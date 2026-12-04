import 'database/database_helper.dart';

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DatabaseHelper.instance.database;
  runApp(const SkyCast());
}

class SkyCast extends StatelessWidget {
  const SkyCast({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Weather App',
    theme: ThemeData.dark(useMaterial3: true).copyWith(
      scaffoldBackgroundColor: const Color(0xff09172c),
      colorScheme: const ColorScheme.dark(primary: Color(0xff7de3ff)),
    ),
    home: const WeatherHome(),
  );
}

class City {
  final String name;
  final double lat, lon;
  const City(this.name, this.lat, this.lon);
  factory City.fromJson(Map j) => City(
    j['name'].toString(),
    (j['latitude'] as num).toDouble(),
    (j['longitude'] as num).toDouble(),
  );
  Map<String, dynamic> toJson() => {
    'name': name,
    'latitude': lat,
    'longitude': lon,
  };
}

class WeatherHome extends StatefulWidget {
  const WeatherHome({super.key});
  @override
  State<WeatherHome> createState() => _WeatherHomeState();
}

class _WeatherHomeState extends State<WeatherHome> {
  final db = DatabaseHelper.instance;
  City city = const City('Islamabad', 33.6844, 73.0479);
  Map<String, dynamic>? data;
  String? error;
  bool loading = true, fahrenheit = false;
  int tab = 0, request = 0;
  List<City> saved = [];
  final search = TextEditingController();
  List<City> results = [];
  String searchStatus = 'Search any city worldwide';
  @override
  void initState() {
    super.initState();
    init();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> init() async {
    final cities = await db.getCities();
    final unit = await db.getSetting('unit');

    if (!mounted) return;

    setState(() {
      saved = cities.map((c) => City.fromJson(c)).toList();
      fahrenheit = unit == 'F';
    });

    await load(city);
  }

  Future<void> load(City c) async {
    await db.saveSearch(c.name);
    final id = ++request;
    setState(() {
      city = c;
      loading = true;
      error = null;
      data = null;
    });
    try {
      final u = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': '${c.lat}',
        'longitude': '${c.lon}',
        'current': 'temperature_2m,relative_humidity_2m,apparent_temperature,is_day,precipitation,weather_code,surface_pressure,wind_speed_10m,wind_direction_10m',
        'hourly': 'temperature_2m,weather_code,precipitation_probability',
        'daily': 'weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,precipitation_probability_max',
        'timezone': 'auto',
        'forecast_days': '7',
      });
      final r = await http.get(u).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) throw Exception('Weather service unavailable');
      await db.saveWeather(c.name, r.body);
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      if (!mounted || id != request) return;
      setState(() {
        data = j;
        loading = false;
      });
    } catch (e) {
      final cached = await db.getWeather(c.name);

if (!mounted || id != request) return;

if (cached != null) {
  setState(() {
    data = jsonDecode(cached['weather_data'] as String)
        as Map<String, dynamic>;
    loading = false;
    error = null;
  });

  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('Offline: Showing saved weather'),
    ),
  );

  return;
}
      if (!mounted || id != request) return;
      setState(() {
        error = 'Unable to load weather. Check your connection and retry.';
        loading = false;
      });
    }
  }

  Future<void> locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw Exception('Enable location services');
      }
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) {
        p = await Geolocator.requestPermission();
      }
      if (p == LocationPermission.denied ||
          p == LocationPermission.deniedForever) {
        throw Exception('Location permission required');
      }
      final pos = await Geolocator.getCurrentPosition().timeout(
        const Duration(seconds: 20),
      );
      if (!mounted) return;
      setState(() => tab = 0);
      await load(City('Current location', pos.latitude, pos.longitude));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> findCity() async {
    final q = search.text.trim();
    if (q.isEmpty) return;
    setState(() => searchStatus = 'Searching…');
    try {
      final r = await http
          .get(
            Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
              'name': q,
              'count': '10',
              'language': 'en',
              'format': 'json',
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw Exception();
      final list = (jsonDecode(r.body)['results'] ?? []) as List;
      if (!mounted || search.text.trim() != q) return;
      setState(() {
        results = list
            .map(
              (j) => City(
                '${j['name']}, ${j['country'] ?? ''}',
                (j['latitude'] as num).toDouble(),
                (j['longitude'] as num).toDouble(),
              ),
            )
            .toList();
        searchStatus = results.isEmpty ? 'No cities found' : 'Search results';
      });
    } catch (e) {
      if (mounted) setState(() => searchStatus = 'Search failed. Try again.');
    }
  }

  Future<void> favorite(City c) async {
    final cities = await db.getCities();

    for (final item in cities) {
      if (item['latitude'] == c.lat && item['longitude'] == c.lon) {
        await db.deleteCity(item['id'] as int);

        final updated = await db.getCities();
        if (!mounted) return;

        setState(() {
          saved = updated.map((e) => City.fromJson(e)).toList();
        });
        return;
      }
    }

    await db.insertCity(c.name, c.lat, c.lon);

    final updated = await db.getCities();
    if (!mounted) return;

    setState(() {
      saved = updated.map((e) => City.fromJson(e)).toList();
    });
  }

  String temp(dynamic n) =>
      n is num ? '${(fahrenheit ? n * 9 / 5 + 32 : n).round()}°' : '—';
  double chartTemp(num n) => fahrenheit ? n * 9 / 5 + 32 : n.toDouble();
  String condition(int c) => c == 0
      ? 'Clear sky'
      : c <= 2
      ? 'Partly cloudy'
      : c == 3
      ? 'Overcast'
      : c <= 48
      ? 'Fog'
      : c <= 57
      ? 'Drizzle'
      : c <= 67
      ? 'Rain'
      : c <= 77
      ? 'Snow'
      : c <= 82
      ? 'Rain showers'
      : c <= 86
      ? 'Snow showers'
      : 'Thunderstorm';
  IconData weatherIcon(int c) => c == 0
      ? Icons.wb_sunny_rounded
      : c <= 2
      ? Icons.wb_cloudy_outlined
      : c <= 48
      ? Icons.cloud
      : c >= 95
      ? Icons.thunderstorm
      : c >= 71 && c <= 77
      ? Icons.ac_unit
      : Icons.water_drop;
  Map get current => data?['current'] ?? {};
  Map get hourly => data?['hourly'] ?? {};
  Map get daily => data?['daily'] ?? {};
  int get start {
    final times = hourly['time'] as List;
    final t = current['time'].toString();
    final i = times.indexWhere((x) => x.toString().compareTo(t) >= 0);
    return i < 0 ? 0 : i;
  }

  Widget glass(Widget child) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .09),
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: Colors.white.withValues(alpha: .15)),
    ),
    child: child,
  );
  Widget heading(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      t,
      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
    ),
  );
  Widget metric(IconData icon, String label, String value) => glass(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: const Color(0xff7de3ff)),
        const SizedBox(height: 10),
        Text(label, style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 6),
        Text(
          value,
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
        ),
      ],
    ),
  );
  Widget scroll(List<Widget> children) =>
      ListView(padding: const EdgeInsets.all(18), children: children);
  Widget home() {
    final c = current['weather_code'] as int;
    final day = current['is_day'] == 1;
    return RefreshIndicator(
      onRefresh: () => load(city),
      child: scroll([
        glass(
          Column(
            children: [
              Text(
                day ? 'DAYTIME CONDITIONS' : 'NIGHTTIME CONDITIONS',
                style: const TextStyle(letterSpacing: 3, fontSize: 11),
              ),
              const SizedBox(height: 12),
              Icon(
                c == 0 && !day ? Icons.nightlight_round : weatherIcon(c),
                size: 100,
                color: day ? const Color(0xffffd58a) : const Color(0xffc4ddff),
              ),
              Text(
                temp(current['temperature_2m']),
                style: const TextStyle(
                  fontSize: 78,
                  fontWeight: FontWeight.w200,
                ),
              ),
              Text(condition(c), style: const TextStyle(fontSize: 22)),
              Text(
                'Feels like ${temp(current['apparent_temperature'])}  •  H ${temp(daily['temperature_2m_max'][0])}  L ${temp(daily['temperature_2m_min'][0])}',
              ),
              const SizedBox(height: 12),
              Text(
                'Updated ${current['time'].toString().replaceAll('T', ' ')}',
                style: const TextStyle(color: Colors.white60),
              ),
            ],
          ),
        ),
        heading('Next 24 hours'),
        glass(
          SizedBox(
            height: 110,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: 24,
              itemBuilder: (context, i) {
                final k = start + i;
                return SizedBox(
                  width: 72,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Text(hourly['time'][k].toString().substring(11)),
                      Icon(
                        weatherIcon(hourly['weather_code'][k] as int),
                        color: Colors.lightBlueAccent,
                      ),
                      Text(temp(hourly['temperature_2m'][k])),
                      Text(
                        '${hourly['precipitation_probability'][k]}%',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.lightBlueAccent,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        heading('At a glance'),
        Row(
          children: [
            Expanded(
              child: metric(
                Icons.water_drop,
                'Humidity',
                '${current['relative_humidity_2m']}%',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: metric(
                Icons.air,
                'Wind',
                '${current['wind_speed_10m']} km/h',
              ),
            ),
          ],
        ),
      ]),
    );
  }

  Widget forecast() => scroll([
    heading('Temperature trend'),
    glass(
      SizedBox(
        height: 210,
        child: LineChart(
          LineChartData(
            gridData: const FlGridData(show: true),
            titlesData: const FlTitlesData(
              topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles: AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
            ),
            borderData: FlBorderData(show: false),
            lineBarsData: [
              LineChartBarData(
                spots: List.generate(
                  24,
                  (i) => FlSpot(
                    i.toDouble(),
                    chartTemp(hourly['temperature_2m'][start + i] as num),
                  ),
                ),
                isCurved: true,
                color: Colors.cyanAccent,
                barWidth: 3,
                dotData: const FlDotData(show: false),
                belowBarData: BarAreaData(
                  show: true,
                  color: Colors.cyan.withValues(alpha: .15),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    heading('7-day outlook'),
    glass(
      Column(
        children: List.generate(
          7,
          (i) => ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              weatherIcon(daily['weather_code'][i] as int),
              color: Colors.lightBlueAccent,
            ),
            title: Text(
              DateFormat('EEEE').format(DateTime.parse(daily['time'][i])),
            ),
            subtitle: Text(
              'Rain ${daily['precipitation_probability_max'][i]}%',
            ),
            trailing: Text(
              '${temp(daily['temperature_2m_min'][i])} / ${temp(daily['temperature_2m_max'][i])}',
            ),
          ),
        ),
      ),
    ),
  ]);
  Widget analytics() => scroll([
    heading('Weather intelligence'),
    glass(
      Column(
        children: [
          const Text('WIND DIRECTION'),
          const SizedBox(height: 18),
          Transform.rotate(
            angle: (current['wind_direction_10m'] as num) * math.pi / 180,
            child: const Icon(
              Icons.navigation,
              size: 90,
              color: Colors.cyanAccent,
            ),
          ),
          Text(
            '${current['wind_direction_10m']}°  •  ${current['wind_speed_10m']} km/h',
          ),
          const Text(
            'Direction wind comes from',
            style: TextStyle(color: Colors.white60),
          ),
        ],
      ),
    ),
    Row(
      children: [
        Expanded(
          child: metric(
            Icons.water_drop,
            'Humidity',
            '${current['relative_humidity_2m']}%',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: metric(
            Icons.speed,
            'Pressure',
            '${current['surface_pressure']} hPa',
          ),
        ),
      ],
    ),
    Row(
      children: [
        Expanded(
          child: metric(
            Icons.wb_sunny,
            'Daily max UV',
            '${daily['uv_index_max'][0]}',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: metric(
            Icons.umbrella,
            'Rain',
            '${current['precipitation']} mm',
          ),
        ),
      ],
    ),
    Row(
      children: [
        Expanded(
          child: metric(
            Icons.wb_twilight,
            'Sunrise',
            daily['sunrise'][0].toString().substring(11),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: metric(
            Icons.nights_stay,
            'Sunset',
            daily['sunset'][0].toString().substring(11),
          ),
        ),
      ],
    ),
  ]);
  Widget mapPage() => Column(
    children: [
      Expanded(
        child: FlutterMap(
          key: ValueKey('${city.lat},${city.lon}'),
          options: MapOptions(
            initialCenter: LatLng(city.lat, city.lon),
            initialZoom: 8,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.example.skycast_pro',
            ),
            MarkerLayer(
              markers: [
                Marker(
                  point: LatLng(city.lat, city.lon),
                  width: 110,
                  height: 60,
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xff16385a),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(
                      '${temp(current['temperature_2m'])} ${city.name.split(',').first}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
            const RichAttributionWidget(
              attributions: [
                TextSourceAttribution('© OpenStreetMap contributors'),
              ],
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Text('Live city temperature • Map is not precipitation radar'),
      ),
    ],
  );
  Widget cities() => scroll([
    heading('Explore locations'),
    TextField(
      controller: search,
      onSubmitted: (_) => findCity(),
      decoration: InputDecoration(
        hintText: 'Search city',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: IconButton(
          onPressed: findCity,
          icon: const Icon(Icons.arrow_forward),
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(20)),
      ),
    ),
    const SizedBox(height: 12),
    Text(searchStatus),
    ...results.map(cityTile),
    const SizedBox(height: 20),
    heading('Saved locations'),
    if (saved.isEmpty) const Text('Tap the star to save a city.'),
    ...saved.map(cityTile),
  ]);
  Widget cityTile(City c) => ListTile(
    title: Text(c.name),
    subtitle: Text('${c.lat.toStringAsFixed(2)}, ${c.lon.toStringAsFixed(2)}'),
    leading: const Icon(Icons.location_city),
    trailing: IconButton(
      onPressed: () => favorite(c),
      icon: Icon(
        saved.any((x) => x.lat == c.lat && x.lon == c.lon)
            ? Icons.star
            : Icons.star_border,
      ),
    ),
    onTap: () {
      setState(() => tab = 0);
      load(c);
    },
  );
  Widget settings() => scroll([
    heading('Preferences'),
    glass(
      SwitchListTile(
        title: const Text('Fahrenheit'),
        subtitle: const Text('Change temperature units'),
        value: fahrenheit,
        onChanged: (v) async {
          setState(() => fahrenheit = v);
          final p = await SharedPreferences.getInstance();
          await p.setBool('fahrenheit', v);
        },
      ),
    ),
    glass(
      ListTile(
        leading: const Icon(Icons.my_location),
        title: const Text('Use GPS location'),
        onTap: locate,
      ),
    ),
    glass(
      const ListTile(
        title: Text('SkyCast Pro • 1.0'),
        subtitle: Text('Weather data: Open-Meteo\nMap: OpenStreetMap'),
      ),
    ),
  ]);
  @override
  Widget build(BuildContext context) {
    final day = current['is_day'] == 1;
    final body = tab == 4
        ? cities()
        : tab == 5
        ? settings()
        : loading
        ? const Center(child: CircularProgressIndicator())
        : error != null
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(error!, textAlign: TextAlign.center),
                TextButton(
                  onPressed: () => load(city),
                  child: const Text('Retry'),
                ),
              ],
            ),
          )
        : switch (tab) {
            0 => home(),
            1 => forecast(),
            2 => mapPage(),
            _ => analytics(),
          };
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'SKYCAST PRO',
              style: TextStyle(fontSize: 12, letterSpacing: 3),
            ),
            Text(city.name, style: const TextStyle(fontSize: 20)),
          ],
        ),
        actions: [
          IconButton(onPressed: locate, icon: const Icon(Icons.my_location)),
          IconButton(
            onPressed: () => setState(() => tab = 5),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: day
                ? [
                    const Color(0xff276b9d),
                    const Color(0xff102b48),
                    const Color(0xff09172c),
                  ]
                : [
                    const Color(0xff24345d),
                    const Color(0xff111d39),
                    const Color(0xff071323),
                  ],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: SkyPainter(day)),
              ),
            ),
            SafeArea(child: body),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xff101f35),
        selectedIndex: tab == 5 ? 4 : tab,
        onDestinationSelected: (v) => setState(() => tab = v),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.cloud_outlined),
            label: 'Today',
          ),
          NavigationDestination(
            icon: Icon(Icons.show_chart),
            label: 'Forecast',
          ),
          NavigationDestination(icon: Icon(Icons.map_outlined), label: 'Map'),
          NavigationDestination(icon: Icon(Icons.insights), label: 'Details'),
          NavigationDestination(icon: Icon(Icons.search), label: 'Cities'),
        ],
      ),
    );
  }
}

class SkyPainter extends CustomPainter {
  final bool day;
  SkyPainter(this.day);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint();
    if (!day) {
      p.color = Colors.white.withValues(alpha: .35);
      final r = math.Random(42);
      for (int i = 0; i < 55; i++) {
        canvas.drawCircle(
          Offset(
            r.nextDouble() * size.width,
            r.nextDouble() * size.height * .6,
          ),
          r.nextDouble() * 1.5,
          p,
        );
      }
    }
    for (int i = 0; i < 9; i++) {
      final x = size.width * (i % 4) / 3;
      final y = 90.0 + (i ~/ 4) * 85;
      p.shader = RadialGradient(
        colors: [
          Colors.white.withValues(alpha: day ? 0.14 : 0.07),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: Offset(x, y), radius: 100));
      canvas.drawCircle(Offset(x, y), 100, p);
    }
  }

  @override
  bool shouldRepaint(covariant SkyPainter oldDelegate) =>
      oldDelegate.day != day;
}
