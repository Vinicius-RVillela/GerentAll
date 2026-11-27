import 'package:flutter/material.dart';

import 'api/api_cliente.dart';
import 'app.dart';

void main() {
  runApp(GerentAllApp(api: ApiCliente()));
}
