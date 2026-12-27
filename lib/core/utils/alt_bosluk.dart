import 'package:flutter/widgets.dart';

/// Altta klavyenin ya da telefonun gezinme çubuğunun kapladığı yer. Uygulama ekranın kenarına
/// kadar çizildiği için bu eklenmezse en alttaki düğme çubuğun altında kalır.
double altBosluk(BuildContext context) => MediaQuery.viewInsetsOf(context).bottom + MediaQuery.paddingOf(context).bottom;
