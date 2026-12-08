// Valori attesi di scipy.signal.spectrogram sulle due serie sintetiche (finestra Hann, 90% di sovrapposizione).
// ignore_for_file: prefer_single_quotes
const Map<String, Map<String, double>> kGoldSpecgram = {
  'ton': {'nper': 240.0, 'nf': 31.0, 'nt': 40.0, 't0': 30.0, 't1': 264.0, 'f1': 0.5, 'sum': 1440886.6249130915, 'max': 13070.762806387285, 'min': 0.02618630672981104, 'e00': 35.14357719310816, 'e5_3': 180.53844203964903, 'elast': 6.367077891521529, 'emid': 644.1948539512922, 'xlen': 1183.0},
  'fas': {'nper': 240.0, 'nf': 31.0, 'nt': 14.0, 't0': 30.0, 't1': 108.0, 'f1': 0.5, 'sum': 1639590.5782956518, 'max': 65907.64343155125, 'min': 0.12609973608691402, 'e00': 64.62029473311874, 'e5_3': 18423.67661262494, 'elast': 9.112098396021654, 'emid': 89.88656872318606, 'xlen': 564.0},
};
