module UtilsTests
    using Constellation

    function versionValide(version::AbstractString)
        composantes = split(version, ".")
        if length(composantes) != 3
            return false
        end
        for x in composantes
            if !estNumérique(x)
                return false
            end
        end
        return true
    end

    function estNumérique(x)
        return tryparse(Float64, x) !== nothing
    end

    function avecServeurTest(f::Function)
        Base.Filesystem.mktempdir() do dossier
            Constellation.avecServeur(dossier = dossier, mode="dév") do port, codeSecret
                f(port, codeSecret)
            end
        end
    end

    function avecServeurEtClientTest(f::Function)
        Base.Filesystem.mktempdir() do dossier
            Constellation.avecServeurEtClient(dossier = dossier, mode="dév") do client
                f(client)
            end
        end
    end

    function attendreDossierExiste(dossier::AbstractString)
        while true
            if isdir(dossier)
                return
            end
            sleep(0.1)
        end
    end

    export versionValide, estNumérique, avecServeurTest
end