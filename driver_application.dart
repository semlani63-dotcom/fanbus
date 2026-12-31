class DriverApplication {
  const DriverApplication({
    required this.firstName,
    required this.lastName,
    required this.phone,
    required this.whatsapp,
    required this.busYear,
  });

  final String firstName;
  final String lastName;
  final String phone;
  final String whatsapp;
  final int busYear;

  String? validate(int currentYear) {
    for (final value in [firstName, lastName]) {
      if (value.trim().isEmpty || value.trim().length > 100) {
        return 'أدخل الاسم واللقب، بحد أقصى 100 حرف لكل منهما.';
      }
    }
    for (final value in [phone, whatsapp]) {
      if (value.trim().length < 6 || value.trim().length > 32) {
        return 'أدخل رقم الهاتف ورقم واتساب بصورة صحيحة.';
      }
    }
    if (busYear < 2010 || busYear > currentYear) {
      return 'سنة صنع الحافلة يجب أن تكون من 2010 إلى $currentYear.';
    }
    return null;
  }

  Map<String, dynamic> toRpc(String photoPath) => {
    'p_first_name': firstName.trim(),
    'p_last_name': lastName.trim(),
    'p_phone': phone.trim(),
    'p_whatsapp': whatsapp.trim(),
    'p_bus_year': busYear,
    'p_bus_photo_path': photoPath,
  };
}
