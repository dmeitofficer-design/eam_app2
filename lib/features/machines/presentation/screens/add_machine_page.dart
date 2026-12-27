// lib/features/machines/presentation/screens/add_machine_page.dart

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/utils/feedback.dart';
import '../../../engineers/presentation/bloc/engineers_bloc.dart';
import '../../data/models/installed_machine.dart';
import '../../data/repositories/machines_repository.dart';
import '../bloc/machines_bloc.dart';
import '../widgets/machine_form.dart';

class AddMachinePage extends StatefulWidget {
  const AddMachinePage({
    super.key,
    required this.hospitalId,
    this.existingMachine,
  });

  final String hospitalId;
  final InstalledMachine? existingMachine;

  @override
  State<AddMachinePage> createState() => _AddMachinePageState();
}

class _AddMachinePageState extends State<AddMachinePage> {
  final _form = GlobalKey<FormState>();
  late final _data = MachineFormData(widget.existingMachine);
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    context.read<EngineersBloc>().add(const EngineersFetchAll());
    if (_data.ips.isEmpty) _data.ips.add(_data.text(defaultMachineIp));
  }

  @override
  void dispose() {
    _data.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!FormPage.check(_form)) return;
    setState(() => _saving = true);
    try {
      await _data.save(context.read<MachinesRepository>(), widget.hospitalId);
      if (!mounted) return;
      context.read<MachinesBloc>().add(MachinesFetchRequested(widget.hospitalId));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      AppFeedback.error(context, e.toString());
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final edit = widget.existingMachine != null;
    return FormPage(
      title: Text(edit ? 'Edit machine' : 'Add machine'),
      form: _form,
      saveLabel: edit ? 'Save changes' : 'Add machine',
      saving: _saving,
      onSave: _save,
      sections: [MachineFormSections(data: _data, onChanged: () => setState(() {}))],
    );
  }
}
