clear; clc; close all;

%% 1. Chargement du fichier
chemin_entree = 'C:\Users\DELL\Documents\MATLAB\Paderborn University Bearing Datacenter\KI18';

if isfolder(chemin_entree)
    fichiers_trouves = dir(fullfile(chemin_entree, 'N15_M07_F04_*_8.mat'));
    if isempty(fichiers_trouves)
        fichiers_trouves = dir(fullfile(chemin_entree, '*.mat'));
    end
    if isempty(fichiers_trouves)
        error('Aucun fichier .mat trouve dans le dossier : %s', chemin_entree);
    end
    chemin_fichier = fullfile(fichiers_trouves(1).folder, fichiers_trouves(1).name);
    fprintf('Fichier choisi : %s\n', fichiers_trouves(1).name);
elseif isfile(chemin_entree)
    chemin_fichier = chemin_entree;
else
    error('Chemin invalide : %s', chemin_entree);
end

S = load(chemin_fichier);
champs = fieldnames(S);
donnees = S.(champs{1});
[~, nom_sans_ext] = fileparts(chemin_fichier);

%% 2. Extraction du signal de vibration
signal_vibration = [];
if isfield(donnees, 'Y')
    Y = donnees.Y;
    for i = 1:numel(Y)
        nom = '';
        if isfield(Y(i),'Name');     nom = Y(i).Name;
        elseif isfield(Y(i),'name'); nom = Y(i).name;
        end
        if ischar(nom) && contains(lower(nom), 'vibration')
            if isfield(Y(i),'Data'); signal_vibration = Y(i).Data;
            else;                    signal_vibration = Y(i).data;
            end
            break
        end
    end
end

if isempty(signal_vibration)
    error('Signal de vibration introuvable.');
end
signal_vibration = signal_vibration(:);
Fs = 64000;

fprintf('Signal : %s\n', nom_sans_ext);
fprintf('Echantillons : %d  |  Duree : %.3f s  |  Fs : %d Hz\n', ...
    length(signal_vibration), length(signal_vibration)/Fs, Fs);

%% 3. Kurtosis signal brut
fprintf('\nKurtosis signal BRUT : %.4f\n', kurtosis(signal_vibration));

%% 4. Recherche automatique 
f_bas_fixe = 4000;

f_hauts    = 8000;

kurtosis_vals = zeros(1, numel(f_hauts));

fprintf('\n--- Kurtosis du signal filtre selon f_haut (f_bas fixe = %d Hz) ---\n', f_bas_fixe);
fprintf('%-15s | %-15s | %-20s\n', 'f_bas (Hz)', 'f_haut (Hz)', 'Kurtosis signal filtre');
fprintf('%s\n', repmat('-', 1, 55));

for idx = 1:numel(f_hauts)
    f_haut     = f_hauts(idx);
    [b_t, a_t] = butter(4, [f_bas_fixe f_haut]/(Fs/2), 'bandpass');
    sig_t      = filtfilt(b_t, a_t, signal_vibration);
    kurtosis_vals(idx) = kurtosis(sig_t);
    fprintf('%-15d | %-15d | %-20.4f\n', f_bas_fixe, f_haut, kurtosis_vals(idx));
end

%% 5. Decision sain ou defaut + bande optimale

idx_ref  = find(f_hauts == 2000);
kurt_ref = kurtosis_vals(idx_ref);
seuil    = 6;

if kurt_ref > seuil
    [kurt_opt, best_idx] = max(kurtosis_vals);
    f_haut_opt           = f_hauts(best_idx);
    classe               = 'DEFAUT';
else
    [~, best_idx] = min(abs(kurtosis_vals - 3));
    kurt_opt      = kurtosis_vals(best_idx);
    f_haut_opt    = f_hauts(best_idx);
    classe        = 'SAIN';
end

fprintf('\n=> Classe detectee : %s\n', classe);
fprintf('=> Bande optimale  : [%d - %d] Hz\n', f_bas_fixe, f_haut_opt);
fprintf('=> Kurtosis        : %.4f\n', kurt_opt);

%% 6. Filtre final passe-bande avec bande optimale
ordre         = 4;
[b, a]        = butter(ordre, [f_bas_fixe f_haut_opt]/(Fs/2), 'bandpass');
signal_filtre = filtfilt(b, a, signal_vibration);

fprintf('\nFiltre Butterworth passe-bande ordre %d | bande [%d - %d] Hz\n', ...
    ordre, f_bas_fixe, f_haut_opt);

%% 7. Calcul des features sur le signal filtre
x          = signal_filtre;
x_abs      = abs(x);
x_mean_abs = mean(x_abs);
x_peak     = max(x_abs);
x_rms      = sqrt(mean(x.^2));

RMS             = x_rms;
Kurtosis_val    = kurtosis(x);
Skewness_val    = skewness(x);
CrestFactor     = x_peak / x_rms;
ClearanceFactor = x_peak / (mean(sqrt(x_abs)))^2;
ShapeFactor     = x_rms / x_mean_abs;
ImpulseFactor   = x_peak / x_mean_abs;

%% 8. Tableau
FeatureNames = {
    'RMS';
    'Kurtosis';
    'Skewness';
    'Crest Factor';
    'Clearance Factor';
    'Shape Factor';
    'Impulse Factor'
};

Values = [
    RMS;
    Kurtosis_val;
    Skewness_val;
    CrestFactor;
    ClearanceFactor;
    ShapeFactor;
    ImpulseFactor
];

T = table(FeatureNames, Values);
fprintf('\n--- Features signal filtre - %s - Classe : %s ---\n', ...
    nom_sans_ext, classe);
fprintf('Filtre Butterworth passe-bande ordre %d | bande [%d-%d] Hz\n\n', ...
    ordre, f_bas_fixe, f_haut_opt);
disp(T);

