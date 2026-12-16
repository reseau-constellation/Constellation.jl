import JSON

function obtVersionServeur(exe::AbstractString = "constl")
    readchomp(`$exe version`)
end


function lancerServeur(;
    port::Int = 0,
    exe::AbstractString = "constl",
    dossier::AbstractString = "",
    mode::AbstractString = "prod",
)
    commande = [exe, "lancer", "-m", "--mode", mode]  # Activer mode communication machine avec `-m`

    if port != 0
        push!(commande, "--port", string(port))
    end
    if dossier != ""
        push!(commande, "--dossier", dossier)
    end

    proc = open(Cmd(commande), read = true, write = true)

    function fermer()
        print(proc, "\n")
        while true
            sortie = readline(proc)
            if occursin("MESSAGE MACHINE :", sortie)
                message = JSON.parse(split(sortie, "MESSAGE MACHINE :")[2])
                if (message["type"] == "NŒUD FERMÉ")
                    return
                end
            end
        end
    end
    while true
        sortie = readline(proc)
        if occursin("MESSAGE MACHINE :", sortie)
            message = JSON.parse(split(sortie, "MESSAGE MACHINE :")[2])
            if (message["type"] == "NŒUD PRÊT")
                portFinal = message["port"]
                codeSecret = message["codeSecret"]
                return (portFinal, codeSecret, fermer)
            end
        end
    end
end


function avecServeur(
    f::Function,
    ;
    port::Int = 0,
    exe::AbstractString = "constl",
    dossier::AbstractString = "",
    mode::AbstractString = "prod",
)
    (port, codeSecret, fermerServeur) =
        lancerServeur(port = port, exe = exe, dossier = dossier, mode = mode)
    try
        f(port, codeSecret)
    finally
        fermerServeur()
    end
end
