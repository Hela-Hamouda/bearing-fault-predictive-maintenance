clear; clc; close all;

%% 1. Dossier OU fichier .mat a analyser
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
    fprintf('Dossier indique -> fichier choisi automatiquement : %s\n', fichiers_trouves(1).name);
elseif isfile(chemin_entree)
    chemin_fichier = chemin_entree;
else
    error('Le chemin indique n''existe pas (ni dossier, ni fichier) : %s', chemin_entree);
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
        if isfield(Y(i),'Name'); nom = Y(i).Name; elseif isfield(Y(i),'name'); nom = Y(i).name; end
        if ischar(nom) && contains(lower(nom), 'vibration')
            if isfield(Y(i),'Data'); signal_vibration = Y(i).Data; else; signal_vibration = Y(i).data; end
            break
        end
    end
end
if isempty(signal_vibration)
    error('Signal de vibration introuvable dans ce fichier.');
end
signal_vibration = signal_vibration(:);

Fs = 64000;

%% 3. Code du roulement + classe dominante (Sain / OR / IR)
tokens_code = regexp(nom_sans_ext, '_([A-Za-z]+\d+)_\d+$', 'tokens');
if ~isempty(tokens_code)
    code_roulement = tokens_code{1}{1};
else
    code_roulement = 'inconnu';
end

dominante = classe_dominante(code_roulement);
fprintf('Roulement %s -> classe dominante : %s\n', code_roulement, dominante);

%% 4. Vitesse -> fn ; fo/fi par correspondance exacte avec l'article
tokens = regexp(nom_sans_ext, '^N(\d+)_M', 'tokens');
if ~isempty(tokens)
    vitesse_rpm = str2double(tokens{1}{1}) * 100;
else
    vitesse_rpm = 1500;
    warning('Vitesse non extraite, valeur par defaut 1500 rpm utilisee.');
end
fn = vitesse_rpm / 60;


ratio_o = 76.25 / 25;
ratio_i = 123.3 / 25;
fo = ratio_o * fn;
fi = ratio_i * fn;

fprintf('fn = %.2f Hz | fo (BPFO) = %.2f Hz | fi (BPFI) = %.2f Hz\n', fn, fo, fi);

%% 5. Construction des frequences theoriques selon la classe dominante
freq_cibles = [];
labels_cibles = {};
couleurs_cibles = {};

switch dominante
    case 'Sain'
        freq_cibles = fn;
        labels_cibles = {'fn'};
        couleurs_cibles = {'k'};
        fprintf('Roulement sain : aucune frequence de defaut a verifier.\n');

    case 'OR'
        freq_cibles(end+1) = fn; labels_cibles{end+1} = 'fn'; couleurs_cibles{end+1} = 'k';
        for m = 1:3
            freq_cibles(end+1) = m*fo;
            labels_cibles{end+1} = sprintf('%dfo', m);
            couleurs_cibles{end+1} = 'r';
        end

    case 'IR'
        for m = 1:5
            freq_cibles(end+1) = m*fn;
            labels_cibles{end+1} = sprintf('%dfn', m);
            couleurs_cibles{end+1} = 'r';
        end
        for k = -4:4
            f_val = fi + k*fn;
            if f_val > 0
                freq_cibles(end+1) = f_val;
                if k == 0; labels_cibles{end+1} = 'fi';
                else; labels_cibles{end+1} = sprintf('fi%+dfn', k); end
                couleurs_cibles{end+1} = 'b';
            end
        end
        for k = -3:1
            f_val = 2*fi + k*fn;
            if f_val > 0
                freq_cibles(end+1) = f_val;
                if k == 0; labels_cibles{end+1} = '2fi';
                else; labels_cibles{end+1} = sprintf('2fi%+dfn', k); end
                couleurs_cibles{end+1} = [0 0.6 0];
            end
        end

    otherwise
        warning('Classe non reconnue, affichage de fn/fo/fi par defaut.');
        freq_cibles = [fn, fo, fi];
        labels_cibles = {'fn', 'fo', 'fi'};
        couleurs_cibles = {'k', 'r', 'b'};
end

%% 6. Filtre de Butterworth passe-bande (pour eviter les signaux indesirables)
f_bas = 4000;
f_haut = 8000;  
ordre  = 4;

[b_filt, a_filt] = butter(ordre, [f_bas f_haut]/(Fs/2), 'bandpass');
signal_filtre = filtfilt(b_filt, a_filt, signal_vibration);

%% 7. Analyse d'enveloppe (Hilbert) sur le signal filtre
signal_centre = signal_filtre - mean(signal_filtre);
enveloppe = abs(hilbert(signal_centre));
enveloppe = enveloppe %%- mean(enveloppe);

%% 8. Spectre de l'enveloppe (FFT), avec fenetre de Hanning
N = numel(signal_filtre);
%%fenetre = hann(N);                  % fenetre de Hanning 
%%enveloppe_fenetree = enveloppe .* fenetre;

X = fft(enveloppe);
X = X(1:floor(N/2)+1);
amp = abs(X) / (N/2);                
amp(2:end-1) = 2 * amp(2:end-1);
f = (0:floor(N/2)) * (Fs / N);
amp_db = 20*log10(amp / max(amp));

%% 9. Affichage 0-300 Hz avec les frequences theoriques adaptees
idx_plot = f <= 300;

figure('Name', 'Spectre d''enveloppe');
plot(f(idx_plot), amp_db(idx_plot), 'b');
hold on;
for k = 1:numel(freq_cibles)
    if freq_cibles(k) <= 300
        xline(freq_cibles(k), '--', labels_cibles{k}, ...
            'Color', couleurs_cibles{k}, 'LabelVerticalAlignment', 'bottom');
    end
end
xlabel('Frequence [Hz]'); ylabel('Amplitude [dB]');
title(['Spectre d''enveloppe - ' nom_sans_ext ' (' dominante ')'], 'Interpreter', 'none');
grid on;
ylim([-60 0]);

%% 10. Verification quantitative des pics
[pics, freq_pics] = findpeaks(amp_db(idx_plot), f(idx_plot), 'MinPeakHeight', -40);

fprintf('\n--- Pics identifies pres des frequences theoriques ---\n');
for k = 1:numel(freq_cibles)
    if freq_cibles(k) > 300; continue; end
    [ecart, idx] = min(abs(freq_pics - freq_cibles(k)));
    if ~isempty(idx) && ecart < 3
        fprintf('%-10s theorique = %6.2f Hz  ->  pic mesure = %6.2f Hz (%.1f dB)\n', ...
            labels_cibles{k}, freq_cibles(k), freq_pics(idx), pics(idx));
    else
        fprintf('%-10s theorique = %6.2f Hz  ->  aucun pic net trouve a proximite\n', ...
            labels_cibles{k}, freq_cibles(k));
    end
end



%  FONCTION LOCALE

function dominante = classe_dominante(code)

    sains = {'K001','K002','K003','K004','K005','K006'};
    OR_codes = {'KA01','KA03','KA05','KA06','KA07','KA08','KA09', ...
                'KA04','KA15','KA16','KA22','KA30','KB27'};
    IR_codes = {'KI01','KI03','KI05','KI07','KI08', ...
                'KI04','KI14','KI16','KI17','KI18','KI21','KB23','KB24'};

    if any(strcmp(code, sains))
        dominante = 'Sain';
    elseif any(strcmp(code, OR_codes))
        dominante = 'OR';
    elseif any(strcmp(code, IR_codes))
        dominante = 'IR';
    else
        dominante = 'Inconnu';
    end
end