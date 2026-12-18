import WebSockets
import DataFrames
import JSON
import UUIDs
import Sockets
import HTTP

include("utils/événements.jl")
include("serveur.jl")

mutable struct Client
    port::Int
    codeSecret::String
    émetteur::Émetteur
    ws::WebSockets.WebSocket{Sockets.TCPSocket}
    Client(; port, codeSecret, émetteur) = new(port, codeSecret, émetteur)
end

function avecClient(f::Function, port::Int)
    codeSecret = demanderCodeSecret(port)
    avecClient(f, port, codeSecret)
end
function avecClient(f::Function, port::Int, codeSecret::String)
    client = Client(; port = port, codeSecret = codeSecret, émetteur = Émetteur())

    WebSockets.open(
        string("ws://localhost:", port, "?code=", HTTP.escapeuri(codeSecret)),
    ) do ws_client
        client.ws = ws_client
        @async begin
            while true
                data, success = WebSockets.readguarded(ws_client)
                if success
                    données_dict = Dict{String,Any}()
                    JSON.parse!(String(data), données_dict)
                    émettre(client.émetteur, "message", données_dict)
                else
                    break
                end
            end
        end
        f(client)
    end
end

function avecServeurEtClient(
    f::Function;
    port::Int = 0,
    exe::AbstractString = "constl",
    dossier::AbstractString = "",
    mode::AbstractString = "prod",
)
    avecServeur(;
        port = port,
        exe = exe,
        dossier = dossier,
        mode = mode,
    ) do port, codeSecret
        avecClient(f, port, codeSecret)
    end
end

function demanderCodeSecret(port::Int)
    idDemande = string("Julia ", String(rand()))
    réponse = HTTP.get(
        string("http://localhost:", port, "/demande/", requête);
        query = ["id" => idDemande],
    )

    String(réponse.body)
end

function attendreRéponse(client::Client, idRequête::AbstractString, type::AbstractString)
    cond = Condition()

    f(message) = begin
        if message["idRequête"] == idRequête
            if message["type"] == "erreur"
                notify(cond, message["erreur"], error = true)
            elseif message["type"] == type
                oublierLorsque(client.émetteur, "message", f)
                if "résultat" in keys(message)
                    notify(cond, message["résultat"])
                elseif "fonctions" in keys(message)
                    notify(cond, message["fonctions"])
                else
                    notify(cond)
                end
            end
        end
    end

    lorsque(client.émetteur, "message", f)
    cond
end

function suivreRéponse(
    f::Function,
    client::Client,
    idRequête::AbstractString,
    type::AbstractString,
)
    function fMessage(message)
        if message["idRequête"] == idRequête && message["type"] == type
            f(message["données"])
        end
    end

    lorsque(client.émetteur, "message", fMessage)

    () -> oublierLorsque(client.émetteur, "message", fMessage)
end

function action(client::Client, adresseFonction::String, args::Dict)
    # Créer requète
    idRequête = string(UUIDs.uuid4())
    requète = Dict([
        ("type", "action"),
        ("fonction", split(adresseFonction, ".")),
        ("args", args),
        ("idRequête", idRequête),
    ])

    # Ajouter un écouteur au client
    prêt = attendreRéponse(client, idRequête, "action")

    # Envoyer requète au client
    write(client.ws, JSON.json(requète))

    # Attendre et rendre la réponse
    résultat = wait(prêt)
end

function action(client::Client, adresseFonction::String)
    action(client, adresseFonction, Dict())
end

function suivre(
    f::Function,
    client::Client,
    adresseFonction::String,
    args::Dict,
    nomArgFonction::String = "f",
)
    # Créer requète
    idRequête = string(UUIDs.uuid4())
    requète = Dict([
        ("idRequête", idRequête),
        ("type", "suivre"),
        ("fonction", split(adresseFonction, ".")),
        ("args", args),
        ("nomArgFonction", nomArgFonction),
    ])

    # Créer écoute réponse suivrePrêt sur client
    suiviPrêt = attendreRéponse(client, idRequête, "suivrePrêt")

    # Créer écoute réponse données sur client
    oublierÉcoute = suivreRéponse(client, idRequête, "suivre") do réponse
        # À faire : en apprendre plus sur les tâches en Julia et puis s'assurer que toutes
        # les tâches ont complété lorsque `oublierÉcoute()` est résolu
        t = @task begin
            f(réponse)
        end
        schedule(t)
    end

    # Envoyer requète au client
    write(client.ws, JSON.json(requète))

    # Attendre réponse requète et rendre la fonction oublier
    retour = wait(suiviPrêt)

    # Rendre fonction oublier
    function oublier()
        requèteOublier =
            Dict([("type", "retour"), ("idRequête", idRequête), ("fonction", "oublier")])
        write(client.ws, JSON.json(requèteOublier))
        oublierÉcoute()
    end

    function générerFRéponse(fn::AbstractString)
        function fRéponse(args)
            requèteRéponse = Dict([
                ("type", "retour"),
                ("idRequête", idRequête),
                ("fonction", fn),
                ("args", args),
            ])
            write(client.ws, JSON.json(requèteRéponse))
        end

    end

    merge(
        Dict([("oublier", oublier)]),
        retour === nothing ? Dict([]) :
        Dict(fn=>générerFRéponse(fn) for fn in retour if fn != "oublier"),
    )
end


function suivreUneFois(
    client::Client,
    adresseFonction::String,
    args::Dict,
    condition::Function = x->true,
)
    # Créer variable pour recevoir le résultat
    résultat = nothing
    cond = Base.Event()
    résolu = false

    # Appeler suivre
    retour = suivre(client, adresseFonction, args) do données
        if résolu 
            return
        end

        if condition(données)
            résultat = données
            résolu = true
            notify(cond)
        end
    end

    # Rendre la réponse
    wait(cond)

    # Lorsque première réponse, annuler tout
    retour["oublier"]()

    résultat
end

function attendreStable(n::Int)
    cond = Base.Event()
    déjàAppelé = false
    précédente = Dict([("val", "nothing")])

    function attendre(val::Any)
        if (déjàAppelé && val == JSON.string(précédente["val"]))
            return false
        end
        déjàAppelé = true

        précédente["val"] = JSON.string(val)
        t = Timer((x::Timer)->notify(cond), n)
        wait(cond)
        close(t)
        précédente["val"] == JSON.string(val)
    end
end

function donnéesÀTableau(données)::DataFrames.DataFrame
    données = deepcopy(données)
    toutesLesColonnes =
        unique(collect(Iterators.flatten(map(d -> collect(keys(d)), données))))
    foreach(d -> foreach(c -> if (!haskey(d, c))
        d[c] = nothing
    end, toutesLesColonnes), données)
    DataFrames.DataFrame(données)
end

function donnéesNuéesÀTableau(données)::DataFrames.DataFrame
    données = deepcopy(données)
    toutesLesColonnes = unique(
        collect(
            Iterators.flatten(map(d -> collect(keys(d["données"]["données"])), données)),
        ),
    )
    donnéesPourTableau = map(
        d -> merge!(
            d["données"]["données"],
            Dict([("auteurs", d["auteurs"]), ("idBd", d["idBd"])]),
        ),
        données,
    )
    foreach(d -> foreach(c -> if (!haskey(d, c))
        d[c] = nothing
    end, toutesLesColonnes), donnéesPourTableau)
    DataFrames.DataFrame(donnéesPourTableau)
end

function obtDonnéesTableauBd(
    client::Client,
    idBd::AbstractString,
    idTableau::AbstractString,
    langues::Union{Vector{String},Nothing} = nothing,
)
    donnéesTableau = suivreUneFois(
        client,
        "bds.tableaux.suivreDonnéesExportation",
        Dict([("idStructure", idBd), ("idTableau", idTableau), ("langues", langues)]),
        attendreStable(1),
    )
    donnéesÀTableau(donnéesTableau["données"])
end

function obtDonnéesTableauNuée(
    client::Client,
    idNuée::AbstractString,
    idTableau::AbstractString,
    langues::Vector{String} = String[],
)
    donnéesNuée = suivreUneFois(
        client,
        "nuées.tableaux.suivreDonnéesExportation",
        Dict([("idStructure", idNuée), ("idTableau", idTableau), ("langues", langues)]),
        attendreStable(2),
    )

    donnéesNuéesÀTableau(donnéesNuée["données"])
end
