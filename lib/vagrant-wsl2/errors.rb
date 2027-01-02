# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    module Errors
      class Wsl2Error < Vagrant::Errors::VagrantError
        error_namespace("vagrant_wsl2.errors")
      end

      class UnsupportedHost < Wsl2Error
        error_key(:unsupported_host)
      end

      class WslNotFound < Wsl2Error
        error_key(:wsl_not_found)
      end

      class WslTooOld < Wsl2Error
        error_key(:wsl_too_old)
      end

      class WslFailed < Wsl2Error
        error_key(:wsl_failed)
      end

      class NoSource < Wsl2Error
        error_key(:no_source)
      end

      class BoxImageNotFound < Wsl2Error
        error_key(:box_image_not_found)
      end

      class ImageNotFound < Wsl2Error
        error_key(:image_not_found)
      end

      class NameTaken < Wsl2Error
        error_key(:name_taken)
      end

      class CatalogInvalid < Wsl2Error
        error_key(:catalog_invalid)
      end

      class DistroUnknown < Wsl2Error
        error_key(:distro_unknown)
      end

      class DistroLegacy < Wsl2Error
        error_key(:distro_legacy)
      end

      class DistroArch < Wsl2Error
        error_key(:distro_arch)
      end

      class GuestSetupFailed < Wsl2Error
        error_key(:guest_setup_failed)
      end

      class IdNotFound < Wsl2Error
        error_key(:id_not_found)
      end

      class ImportedIdNotFound < Wsl2Error
        error_key(:imported_id_not_found)
      end

      class AddressInUse < Wsl2Error
        error_key(:address_in_use)
      end

      class PortInUse < Wsl2Error
        error_key(:port_in_use)
      end

      class TransferFailed < Wsl2Error
        error_key(:transfer_failed)
      end
    end
  end
end
