import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/models/client.dart';
import 'package:truckfastapp/services/client_repository.dart';
import 'package:truckfastapp/nav.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/utils/br_input_formatters.dart';
import 'package:truckfastapp/services/cep_service.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart' as auth;
import 'package:truckfastapp/services/firestore_paths.dart';

class EditClientPage extends StatefulWidget {
  const EditClientPage({super.key, this.initial, this.linkUid, this.goHomeOnSave = false});
  final Client? initial;
  /// Opcional: vincular o novo cadastro ao UID do usuário autenticado
  final String? linkUid;
  /// Quando true, após salvar navega para Home se não puder fazer pop
  final bool goHomeOnSave;

  @override
  State<EditClientPage> createState() => _EditClientPageState();
}

class _EditClientPageState extends State<EditClientPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _email;
  late final TextEditingController _phone;
  late final TextEditingController _document;
  late final TextEditingController _ie;
  late final TextEditingController _cep;
  late final TextEditingController _logradouro;
  late final TextEditingController _numero;
  late final TextEditingController _complemento;
  late final TextEditingController _bairro;
  late final TextEditingController _cidade;
  late final TextEditingController _uf;
  late final TextEditingController _notes;
  bool _saving = false;
  late final ClientRepository _repo;
  bool _ieIsenta = false;
  bool _lookingUpCep = false;
  Timer? _cepDebounce;
  // Tipo de pessoa selecionado para o cadastro
  late String _personType; // 'pf' ou 'pj'
  bool _updatingDoc = false; // evita loop ao reformatar documento

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    _name = TextEditingController(text: i?.name ?? '');
    _email = TextEditingController(text: i?.email ?? '');
    _phone = TextEditingController(text: i?.phone ?? '');
    _document = TextEditingController(text: i?.document ?? '');
    _ie = TextEditingController(text: i?.ie ?? '');
    _cep = TextEditingController(text: i?.addressData?.cep ?? '');
    _logradouro = TextEditingController(text: i?.addressData?.logradouro ?? '');
    _numero = TextEditingController(text: i?.addressData?.numero ?? '');
    _complemento = TextEditingController(text: i?.addressData?.complemento ?? '');
    _bairro = TextEditingController(text: i?.addressData?.bairro ?? '');
    _cidade = TextEditingController(text: i?.addressData?.cidade ?? '');
    _uf = TextEditingController(text: i?.addressData?.uf ?? '');
    _notes = TextEditingController(text: i?.notes ?? '');
    _ieIsenta = i?.ieIsenta ?? false;
    _repo = ClientRepository(FirebaseFirestore.instance, FirebaseStorage.instance);
    // Inicializa o tipo de pessoa: preferência ao valor salvo; se ausente, deduz do documento; senão default PF
    final savedType = i?.personType;
    if (savedType == 'pf' || savedType == 'pj') {
      _personType = savedType!;
    } else {
      final digits = _onlyDigits(_document.text);
      if (digits.length >= 12) {
        _personType = 'pj';
      } else if (digits.length >= 1) {
        _personType = 'pf';
      } else {
        // Sem documento preenchido nem tipo salvo: priorizamos PJ por padrão
        _personType = 'pj';
      }
    }
    // Listener para identificar automaticamente CPF/CNPJ durante a digitação
    _document.addListener(_onDocumentChanged);
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _document.dispose();
    _ie.dispose();
    _cep.dispose();
    _logradouro.dispose();
    _numero.dispose();
    _complemento.dispose();
    _bairro.dispose();
    _cidade.dispose();
    _uf.dispose();
    _notes.dispose();
    _cepDebounce?.cancel();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      // Log auth context for debugging permission issues
      final currentUser = auth.FirebaseAuth.instance.currentUser;
      if (currentUser == null) {
        debugPrint('EditClientPage._save: no Firebase user (auth null)');
      } else {
        debugPrint('EditClientPage._save: uid=${currentUser.uid} email=${currentUser.email} verified=${currentUser.emailVerified}');
      }
      final addr = ClientAddress(
        cep: _onlyDigits(_cep.text).isEmpty ? null : _formatCepForStore(_cep.text),
        logradouro: _logradouro.text.trim().isEmpty ? null : _logradouro.text.trim(),
        numero: _numero.text.trim().isEmpty ? null : _numero.text.trim(),
        complemento: _complemento.text.trim().isEmpty ? null : _complemento.text.trim(),
        bairro: _bairro.text.trim().isEmpty ? null : _bairro.text.trim(),
        cidade: _cidade.text.trim().isEmpty ? null : _cidade.text.trim(),
        uf: _uf.text.trim().isEmpty ? null : _uf.text.trim().toUpperCase(),
      );
      // Garante detecção automática do tipo com base no documento digitado
      final docDigits = _onlyDigits(_document.text);
      final detectedType = docDigits.length > 11 ? 'pj' : 'pf';
      if (detectedType != _personType) {
        debugPrint('EditClientPage._save: ajustando personType auto=$detectedType (antes: $_personType)');
        _personType = detectedType;
      }
      final base = Client(
        id: widget.initial?.id ?? 'new',
        name: _name.text.trim(),
        email: _email.text.trim(),
        phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
        document: _personType == 'pf'
            ? (_sanitizeCpf(_document.text).isEmpty ? null : _sanitizeCpf(_document.text))
            : (_sanitizeCnpj(_document.text).isEmpty ? null : _sanitizeCnpj(_document.text)),
        ie: _personType == 'pj'
            ? (_ieIsenta ? null : (_ie.text.trim().isEmpty ? null : _ie.text.trim()))
            : null,
        ieIsenta: _personType == 'pj' ? _ieIsenta : null,
        addressData: _isAddressFilled(addr) ? addr : null,
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        personType: _personType,
      );
      // Decide corretamente entre criar e atualizar.
      // Quando vier da rota /cadastro-cliente usamos um Client(id: 'new'), então deve criar.
      final isNew = widget.initial == null || (widget.initial?.id == 'new');
      if (isNew) {
        // Attach a uid on create: use linkUid (onboarding) or fallback to current user's uid (admin creating)
        final uidForCreate = widget.linkUid ?? auth.FirebaseAuth.instance.currentUser?.uid;
        debugPrint('EditClientPage._save: calling repo.add with uidForCreate=${uidForCreate ?? '(null)'}');
        await _repo.add(base, uid: uidForCreate);
      } else {
        await _repo.update(base.copyWith(id: widget.initial!.id));
      }
      // Mirror essential info to users/{uid} so Profile/Meus dados reflect it automatically
      try {
        final uid = widget.linkUid ?? auth.FirebaseAuth.instance.currentUser?.uid;
        if (uid != null && uid.isNotEmpty) {
          final Map<String, dynamic> profile = {
            'name': base.name,
            'email': base.email.toLowerCase(),
          };
          if ((base.phone ?? '').isNotEmpty) profile['phone'] = base.phone;
          if ((base.personType ?? 'pf') == 'pj') profile['companyName'] = base.name;
          await FirebaseFirestore.instance
              .collection(FirestorePaths.users)
              .doc(uid)
              .set(profile, SetOptions(merge: true));
          debugPrint('EditClientPage._save: mirrored to users/$uid');
        } else {
          debugPrint('EditClientPage._save: skip mirror to users (uid null)');
        }
      } catch (e) {
        debugPrint('EditClientPage._save: mirror to users failed: $e');
      }
      if (!mounted) return;
      // Preferimos usar go_router: tenta fechar a página; se não puder, vai para Home
      if (context.canPop()) {
        context.pop();
      } else if (widget.goHomeOnSave) {
        context.go(AppRoutes.home);
      }
    } catch (e) {
      debugPrint('Save client failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao salvar cliente')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.initial != null;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: BackAppBar(
        title: Text(isEdit ? 'Editar Cliente' : 'Novo Cliente'),
        actions: [
          IconButton(onPressed: _saving ? null : _save, icon: Icon(Icons.check, color: Theme.of(context).colorScheme.secondary)),
        ],
      ),
      body: AbsorbPointer(
        absorbing: _saving,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              // Seletor PF/PJ
              Text('Tipo de cadastro', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment<String>(value: 'pf', label: Text('Pessoa Física'), icon: Icon(Icons.person_outline)),
                  ButtonSegment<String>(value: 'pj', label: Text('Pessoa Jurídica'), icon: Icon(Icons.business_outlined)),
                ],
                selected: {_personType},
                onSelectionChanged: (s) => setState(() => _personType = s.first),
                showSelectedIcon: false,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                decoration: InputDecoration(
                  labelText: _personType == 'pj' ? 'Razão social' : 'Nome completo',
                  prefixIcon: Icon(_personType == 'pj' ? Icons.business_outlined : Icons.person_outline),
                ),
                validator: (v) {
                  final t = (v ?? '').trim();
                  if (t.isEmpty) return _personType == 'pj' ? 'Informe a razão social' : 'Informe o nome completo';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _email,
                decoration: const InputDecoration(labelText: 'E-mail', prefixIcon: Icon(Icons.email_outlined)),
                keyboardType: TextInputType.emailAddress,
                validator: (v) {
                  final t = (v ?? '').trim();
                  if (t.isEmpty) return 'Informe o e-mail';
                  if (!t.contains('@')) return 'E-mail inválido';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phone,
                decoration: const InputDecoration(labelText: 'Telefone', prefixIcon: Icon(Icons.phone_outlined)),
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _document,
                decoration: InputDecoration(
                  labelText: _personType == 'pj' ? 'CNPJ' : 'CPF',
                  prefixIcon: const Icon(Icons.badge_outlined),
                ),
                keyboardType: TextInputType.number,
                inputFormatters: _personType == 'pj'
                    ? [FilteringTextInputFormatter.digitsOnly, CnpjInputFormatter()]
                    : [FilteringTextInputFormatter.digitsOnly, CpfInputFormatter()],
                validator: (v) {
                  final raw = (v ?? '');
                  final digits = _onlyDigits(raw);
                  if (digits.isEmpty) return _personType == 'pj' ? 'Informe o CNPJ' : 'Informe o CPF';
                  // Validação adaptativa conforme quantidade de dígitos
                  if (digits.length > 11) {
                    if (!_isValidCnpj(digits)) return 'CNPJ inválido';
                  } else {
                    if (!_isValidCpf(digits)) return 'CPF inválido';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              if (_personType == 'pj') ...[
                SwitchListTile(
                  value: _ieIsenta,
                  onChanged: (v) => setState(() => _ieIsenta = v),
                  title: const Text('IE Isenta'),
                  secondary: const Icon(Icons.fact_check_outlined),
                ),
                TextFormField(
                  controller: _ie,
                  enabled: !_ieIsenta,
                  decoration: const InputDecoration(labelText: 'Inscrição Estadual (IE)', prefixIcon: Icon(Icons.fact_check_outlined)),
                ),
              ],
              const SizedBox(height: 12),
              // Endereço completo
              TextFormField(
                controller: _cep,
                decoration: InputDecoration(
                  labelText: 'CEP',
                  prefixIcon: const Icon(Icons.local_post_office_outlined),
                  suffixIcon: _lookingUpCep
                      ? const Padding(
                          padding: EdgeInsets.only(right: 8),
                          child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : null,
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, CepInputFormatter()],
                validator: (v) => _onlyDigits(v ?? '').length == 8 ? null : 'Informe um CEP válido',
                onFieldSubmitted: (_) => _lookupCep(),
                onChanged: _onCepChanged,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _logradouro,
                decoration: const InputDecoration(labelText: 'Logradouro', prefixIcon: Icon(Icons.location_on_outlined)),
                textCapitalization: TextCapitalization.words,
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o logradouro' : null,
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: _numero,
                    decoration: const InputDecoration(labelText: 'Número', prefixIcon: Icon(Icons.tag_outlined)),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o número' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: TextFormField(
                    controller: _complemento,
                    decoration: const InputDecoration(labelText: 'Complemento', prefixIcon: Icon(Icons.add_location_alt_outlined)),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              TextFormField(
                controller: _bairro,
                decoration: const InputDecoration(labelText: 'Bairro', prefixIcon: Icon(Icons.maps_home_work_outlined)),
                textCapitalization: TextCapitalization.words,
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o bairro' : null,
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  flex: 3,
                  child: TextFormField(
                    controller: _cidade,
                    decoration: const InputDecoration(labelText: 'Cidade', prefixIcon: Icon(Icons.location_city_outlined)),
                    textCapitalization: TextCapitalization.words,
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe a cidade' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: _uf,
                    decoration: const InputDecoration(labelText: 'UF', prefixIcon: Icon(Icons.flag_outlined)),
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 2,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z]'))],
                    validator: (v) {
                      final t = (v ?? '').trim().toUpperCase();
                      if (t.length != 2) return 'UF';
                      if (!_ufs.contains(t)) return 'UF';
                      return null;
                    },
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notes,
                decoration: const InputDecoration(labelText: 'Observações', prefixIcon: Icon(Icons.notes_outlined)),
                maxLines: 3,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(backgroundColor: cs.primary, foregroundColor: cs.onPrimary, minimumSize: const Size(double.infinity, 48)),
                icon: Icon(Icons.save, color: cs.onPrimary),
                label: Text(isEdit ? 'Salvar alterações' : 'Cadastrar'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _onDocumentChanged() {
    if (_updatingDoc) return;
    final digits = _onlyDigits(_document.text);
    if (digits.isEmpty) return;
    final newType = digits.length > 11 ? 'pj' : 'pf';
    final formatted = newType == 'pj' ? _formatCnpjPartial(digits) : _formatCpfPartial(digits);
    final shouldUpdateText = _document.text != formatted;
    final shouldUpdateType = newType != _personType;
    if (shouldUpdateText || shouldUpdateType) {
      _updatingDoc = true;
      if (shouldUpdateType) setState(() => _personType = newType);
      // Atualiza o campo já com a máscara apropriada
      _document.value = TextEditingValue(text: formatted, selection: TextSelection.collapsed(offset: formatted.length));
      _updatingDoc = false;
    }
  }

  void _onCepChanged(String _) {
    _cepDebounce?.cancel();
    _cepDebounce = Timer(const Duration(milliseconds: 400), () {
      final d = _onlyDigits(_cep.text);
      if (d.length == 8) {
        _lookupCep();
      }
    });
  }

  Future<void> _lookupCep() async {
    final cepDigits = _onlyDigits(_cep.text);
    if (cepDigits.length != 8) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Informe um CEP válido (8 dígitos)')));
      }
      return;
    }
    setState(() => _lookingUpCep = true);
    try {
      final r = await CepService.fetch(cepDigits);
      _logradouro.text = r.logradouro;
      _bairro.text = r.bairro;
      _cidade.text = r.cidade;
      _uf.text = r.uf.toUpperCase();
      _cep.text = r.cep;
    } catch (e) {
      debugPrint('Falha ao buscar CEP: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível buscar o CEP')));
      }
    } finally {
      if (mounted) setState(() => _lookingUpCep = false);
    }
  }
}

/// Formata a digitação para CNPJ no padrão 00.000.000/0000-00
// CnpjInputFormatter movido para utils/br_input_formatters.dart

/// Formata a digitação para CPF no padrão 000.000.000-00
// CpfInputFormatter movido para utils/br_input_formatters.dart

/// Formata a digitação para CEP no padrão 00000-000
// CepInputFormatter movido para utils/br_input_formatters.dart

String _sanitizeCnpj(String input) => input.replaceAll(RegExp(r'\D'), '');
String _sanitizeCpf(String input) => input.replaceAll(RegExp(r'\D'), '');
String _onlyDigits(String input) => input.replaceAll(RegExp(r'\D'), '');

bool _isValidCnpj(String cnpj) {
  final c = cnpj.replaceAll(RegExp(r'\D'), '');
  if (c.length != 14) return false;
  if (RegExp(r'^(\d)\1{13}\$').hasMatch(c)) return false; // rejeita sequências
  List<int> nums = c.split('').map(int.parse).toList();
  int calc(List<int> base, List<int> weight) =>
      11 - (List.generate(base.length, (i) => base[i] * weight[i]).reduce((a, b) => a + b) % 11);
  final w1 = [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
  var d1 = calc(nums.sublist(0, 12), w1);
  d1 = (d1 >= 10) ? 0 : d1;
  final w2 = [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
  var d2 = calc([...nums.sublist(0, 12), d1], w2);
  d2 = (d2 >= 10) ? 0 : d2;
  return nums[12] == d1 && nums[13] == d2;
}

bool _isValidCpf(String cpf) {
  // Remove todos os caracteres não numéricos corretamente
  final c = cpf.replaceAll(RegExp(r'\D'), '');
  if (c.length != 11) return false;
  if (c.split('').toSet().length == 1) return false; // rejeita sequências
  final nums = c.split('').map(int.parse).toList();
  int calc(int length) {
    var sum = 0;
    var weight = length + 1;
    for (var i = 0; i < length; i++) {
      sum += nums[i] * weight--;
    }
    final mod = sum % 11;
    return mod < 2 ? 0 : 11 - mod;
  }
  final d1 = calc(9);
  final d2 = calc(10);
  return nums[9] == d1 && nums[10] == d2;
}

String _formatCepForStore(String cepText) {
  final d = _onlyDigits(cepText);
  if (d.length != 8) return cepText.trim();
  return '${d.substring(0, 5)}-${d.substring(5)}';
}

bool _isAddressFilled(ClientAddress a) {
  return (a.cep ?? '').isNotEmpty || (a.logradouro ?? '').isNotEmpty || (a.numero ?? '').isNotEmpty || (a.bairro ?? '').isNotEmpty || (a.cidade ?? '').isNotEmpty || (a.uf ?? '').isNotEmpty || (a.complemento ?? '').isNotEmpty;
}

const Set<String> _ufs = {
  'AC','AL','AP','AM','BA','CE','DF','ES','GO','MA','MT','MS','MG','PA','PB','PR','PE','PI','RJ','RN','RS','RO','RR','SC','SP','SE','TO'
};

// extension removed: methods moved into _EditClientPageState to avoid protected-member warnings

// Formata parcialmente (à medida que digita) CPF e CNPJ a partir de dígitos
String _formatCpfPartial(String digits) {
  var result = '';
  for (var i = 0; i < digits.length && i < 11; i++) {
    result += digits[i];
    if (i == 2 || i == 5) result += '.';
    if (i == 8) result += '-';
  }
  return result;
}

String _formatCnpjPartial(String digits) {
  var result = '';
  for (var i = 0; i < digits.length && i < 14; i++) {
    result += digits[i];
    if (i == 1 || i == 4) result += '.';
    if (i == 7) result += '/';
    if (i == 11) result += '-';
  }
  return result;
}
