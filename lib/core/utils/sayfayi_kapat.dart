import 'package:flutter/widgets.dart';

/// Pencereyi yalnız hâlâ en üstteyse kapatır: çift dokunuş ya da gecikmiş kapanış alttaki sayfayı da
/// kapatmasın.
void sayfayiKapat(BuildContext c) {
  if (c.mounted && (ModalRoute.of(c)?.isCurrent ?? false)) Navigator.of(c).pop();
}
