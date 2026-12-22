import 'core/ecg_rec.dart';
import 'core/hr_profile.dart';

const bool hrSupported = false;

Stream<EcgDev> hrScan() => const Stream<EcgDev>.empty();

Stream<HrSample> hrStream(String id) => const Stream<HrSample>.empty();
