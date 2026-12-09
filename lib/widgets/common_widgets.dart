import 'package:flutter/material.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';

/// Small rounded pill used to show machine/account/report status,
/// matching the coloured badges seen throughout the prototype screens.
class StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  const StatusPill({super.key, required this.label, required this.color});

  factory StatusPill.machine(MachineStatus status, {String? suffix}) {
    late Color color;
    late String label;
    switch (status) {
      case MachineStatus.available:
        color = AppColors.statusAvailable;
        label = 'Available';
        break;
      case MachineStatus.reserved:
        color = AppColors.statusReserved;
        label = 'Reserved';
        break;
      case MachineStatus.inUse:
        color = AppColors.statusInUse;
        label = suffix == null ? 'In Use' : 'In Use - $suffix';
        break;
      case MachineStatus.disabled:
        color = AppColors.statusDisabled;
        label = 'Disabled';
        break;
    }
    return StatusPill(label: label, color: color);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// A washer/dryer tile used in the machine grid (Figure 24: List of machines).
class MachineCard extends StatelessWidget {
  final Machine machine;
  final VoidCallback onTap;
  const MachineCard({super.key, required this.machine, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final icon = machine.machineType == MachineType.washer
        ? Icons.water_drop
        : Icons.local_fire_department;
    final iconColor = machine.machineType == MachineType.washer
        ? const Color(0xFF4FA3E3)
        : const Color(0xFFE97A3B);

    String? suffix;
    if (machine.status == MachineStatus.inUse) {
      suffix = machine.remainingLabel;
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [
            BoxShadow(
              color: Color(0x14000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          children: [
            Icon(icon, color: iconColor, size: 30),
            const SizedBox(height: 8),
            Text(
              machine.label,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            StatusPill.machine(machine.status, suffix: suffix),
            if (machine.flagCount > 0) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.flag, size: 12, color: AppColors.danger),
                  const SizedBox(width: 2),
                  Text(
                    '${machine.flagCount}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.danger,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Consistent rounded text field used across auth/registration forms.
class AppTextField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final bool obscure;
  final TextInputType? keyboardType;
  final int maxLines;
  final String? Function(String?)? validator;

  const AppTextField({
    super.key,
    required this.label,
    required this.controller,
    this.obscure = false,
    this.keyboardType,
    this.maxLines = 1,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboardType,
      maxLines: obscure ? 1 : maxLines,
      validator: validator ??
          (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
      decoration: InputDecoration(hintText: label),
    );
  }
}

/// Page heading used on most secondary screens.
class ScreenTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  const ScreenTitle({super.key, required this.title, this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style:
                const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(subtitle!,
              style: const TextStyle(color: AppColors.textSecondary)),
        ],
      ],
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String message;
  const EmptyState({super.key, required this.icon, required this.message});

  @override
  Widget build(BuildContext context) {
    // Wrapped in a scroll view (rather than fixed vertical padding) so this
    // never throws a RenderFlex overflow if it's ever given less vertical
    // space than its natural size — it just scrolls instead.
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: AppColors.textSecondary),
            const SizedBox(height: 10),
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}