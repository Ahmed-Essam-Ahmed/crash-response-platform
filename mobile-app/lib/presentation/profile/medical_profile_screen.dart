import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../application/app_services.dart';
import '../../domain/domain.dart';

/// Name, age, blood type, conditions… sent to the hospital only when a crash
/// is confirmed and nobody taps I'M OK.
class MedicalProfileScreen extends StatefulWidget {
  const MedicalProfileScreen({super.key});

  @override
  State<MedicalProfileScreen> createState() => _MedicalProfileScreenState();
}

class _MedicalProfileScreenState extends State<MedicalProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _age;
  late final TextEditingController _conditions;
  late final TextEditingController _medications;
  late final TextEditingController _allergies;
  late final TextEditingController _notes;
  String? _sex;
  String? _bloodType;

  @override
  void initState() {
    super.initState();
    final p = context.read<AppServices>().medical.current;
    _name = TextEditingController(text: p.fullName);
    _age = TextEditingController(text: p.age?.toString() ?? '');
    _conditions = TextEditingController(text: p.conditions.join(', '));
    _medications = TextEditingController(text: p.medications.join(', '));
    _allergies = TextEditingController(text: p.allergies.join(', '));
    _notes = TextEditingController(text: p.notes);
    _sex = p.sex;
    _bloodType = p.bloodType;
  }

  @override
  void dispose() {
    for (final c in [_name, _age, _conditions, _medications, _allergies, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  static List<String> _split(String s) =>
      [for (final p in s.split(',')) if (p.trim().isNotEmpty) p.trim()];

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final profile = MedicalProfile(
      fullName: _name.text.trim(),
      age: int.tryParse(_age.text.trim()),
      sex: _sex,
      bloodType: _bloodType,
      conditions: _split(_conditions.text),
      medications: _split(_medications.text),
      allergies: _split(_allergies.text),
      notes: _notes.text.trim(),
    );
    await context.read<AppServices>().medical.save(profile);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Medical profile saved')));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    const gap = SizedBox(height: 14);

    return Scaffold(
      appBar: AppBar(title: const Text('Medical profile')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'Shared with the responding hospital only if a crash is confirmed '
                'and you do not tap I\'M OK. Stored encrypted on this phone.',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              gap,
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Full name'),
                textCapitalization: TextCapitalization.words,
              ),
              gap,
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _age,
                      decoration: const InputDecoration(labelText: 'Age'),
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final n = int.tryParse(v.trim());
                        return (n == null || n < 0 || n > 130) ? 'Enter 0–130' : null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: _sex,
                      decoration: const InputDecoration(labelText: 'Sex'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('—')),
                        for (final s in MedicalProfile.sexes)
                          DropdownMenuItem(
                            value: s,
                            child: Text(s[0].toUpperCase() + s.substring(1)),
                          ),
                      ],
                      onChanged: (v) => setState(() => _sex = v),
                    ),
                  ),
                ],
              ),
              gap,
              DropdownButtonFormField<String?>(
                initialValue: _bloodType,
                decoration: const InputDecoration(labelText: 'Blood type'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Unknown')),
                  for (final b in MedicalProfile.bloodTypes)
                    DropdownMenuItem(value: b, child: Text(b)),
                ],
                onChanged: (v) => setState(() => _bloodType = v),
              ),
              gap,
              TextFormField(
                controller: _conditions,
                decoration: const InputDecoration(
                  labelText: 'Medical conditions',
                  helperText: 'Separate with commas, e.g. Asthma, Diabetes',
                ),
              ),
              gap,
              TextFormField(
                controller: _medications,
                decoration: const InputDecoration(labelText: 'Medications'),
              ),
              gap,
              TextFormField(
                controller: _allergies,
                decoration: const InputDecoration(labelText: 'Allergies'),
              ),
              gap,
              TextFormField(
                controller: _notes,
                decoration: const InputDecoration(labelText: 'Notes for paramedics'),
                maxLines: 3,
              ),
              const SizedBox(height: 24),
              FilledButton(onPressed: _save, child: const Text('Save')),
            ],
          ),
        ),
      ),
    );
  }
}
