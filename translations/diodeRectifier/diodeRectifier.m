function [t, vin, vout, id] = diodeRectifier(p)
% DIODERECTIFIER  Half-wave rectifier: source - series resistor - diode - load R parallel C.
%   [t, vin, vout, id] = diodeRectifier(p) with p.Vp, p.f, p.Rs, p.R, p.C, p.Is, p.n, p.T, p.cycles, p.steps
%   Without outputs it draws the voltages and the diode current.

if nargin < 1
    p = struct('Vp', 5, 'f', 50, 'Rs', 1, 'R', 1000, 'C', 47e-6, ...
               'Is', 1e-12, 'n', 1, 'T', 300, 'cycles', 4, 'steps', 200);
end

q  = 1.602176634e-19;            % elementary charge (C)
kB = 1.380649e-23;               % Boltzmann constant (J/K)
Vt = p.n * kB * p.T / q;         % thermal voltage times ideality factor

t   = linspace(0, p.cycles / p.f, p.cycles * p.steps + 1);
dt  = t(2) - t(1);
vin = p.Vp * sin(2 * pi * p.f * t);
vout = zeros(size(t));
id   = zeros(size(t));

v = 0;                           % diode voltage, start value for Newton
for k = 2:numel(t)
    % backward Euler:  vout = (vout_old + dt/C * i) / (1 + dt/(R*C))
    a = 1 / (1 + dt / (p.R * p.C));
    b = a * dt / p.C;
    for it = 1:100
        e = exp(v / Vt);
        i = p.Is * (e - 1);
        F  = vin(k) - v - i * p.Rs - (a * vout(k-1) + b * i);
        dF = -1 - (p.Rs + b) * p.Is * e / Vt;
        dv = -F / dF;
        if abs(dv) > 2 * Vt      % a diode is steep: small steps only
            dv = 2 * Vt * sign(dv);
        end
        v = v + dv;
        if abs(dv) < 1e-12, break, end
    end
    id(k)   = p.Is * (exp(v / Vt) - 1);
    vout(k) = a * vout(k-1) + b * id(k);
end

if nargout == 0
    subplot(2, 1, 1), plot(t * 1e3, vin, t * 1e3, vout), grid on
    ylabel('V'), legend('v_{in}', 'v_{out}'), title('Half-wave rectifier')
    subplot(2, 1, 2), plot(t * 1e3, id * 1e3), grid on
    xlabel('t (ms)'), ylabel('i_D (mA)')
    last = t >= t(end) - 1 / p.f;
    fprintf('mean %.4f V, ripple %.4f V, peak current %.2f mA\n', ...
        mean(vout(last)), max(vout(last)) - min(vout(last)), max(id) * 1e3);
end
end
