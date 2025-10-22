# -*- encoding : utf-8 -*-
require File.expand_path('../../../spec_helper', __FILE__)
require 'deb/s3/manifest'

describe Deb::S3::Manifest do
  before do
    @manifest = Deb::S3::Manifest.new
  end

  describe "#add" do
    it "removes packages which have the same full version" do
      epoch = Time.now.to_i
      existing_package_with_same_full_version = create_package :name => "discourse", :epoch =>  epoch, :version => "0.9.8.3", :iteration => "1"
      new_package = create_package :name => "discourse", :epoch =>  epoch, :version => "0.9.8.3", :iteration => "1"

      @manifest.stub :packages, [existing_package_with_same_full_version] do
        @manifest.add(new_package, preserve_versions=true)
        _(@manifest.packages.length).must_equal 1
      end
    end

    it "does not remove packages based only on the version" do
      existing_package_with_same_version = create_package :name => "discourse", :version => "0.9.8.3", :iteration => "1"
      new_package = create_package :name => "discourse", :version => "0.9.8.3", :iteration => "2"

      @manifest.stub :packages, [existing_package_with_same_version] do
        @manifest.add(new_package, preserve_versions=true)
        _(@manifest.packages.length).must_equal 2
      end
    end

    it "removes any package with the same name, independently of the full version, if preserve_versions is false" do
      existing_packages_with_same_name = [
        create_package(:name => "discourse", :version => "0.9.8.3", :iteration => "1"),
        create_package(:name => "discourse"),
        create_package(:name => "discourse", :version => "0.9.8.4", :iteration => "1", :epoch =>  "2")
      ]
      new_package = create_package :name => "discourse", :version => "0.9.8.5"

      @manifest.stub :packages, existing_packages_with_same_name do
        @manifest.add(new_package, preserve_versions=false)
        _(@manifest.packages).must_equal [new_package]
      end
    end
  end

  describe "#delete_package" do
    it "removes packages which have the same version as one of the versions specified" do
      epoch = Time.now.to_i
      existing_packages_with_same_version = [
        create_package(:name => "discourse", :epoch => epoch, :version => "0.9.8.3", :iteration => "1"),
        create_package(:name => "discourse", :epoch => epoch, :version => "0.9.0.0", :iteration => "1"),
        create_package(:name => "discourse", :epoch => epoch, :version => "0.9.0.0", :iteration => "2"),
      ]
      existing_packages_with_different_version = [
        create_package(:name => "discourse", :epoch => epoch, :version => "0.9.8.3", :iteration => "2"),
      ]
      versions_to_delete = ["#{epoch}:0.9.8.3-1", "0.9.0.0"]

      # We set the attribute instead of stubbing it so that it can be re-assigned in `delete_package`
      @manifest.instance_variable_set(:@packages, existing_packages_with_same_version + existing_packages_with_different_version)

      @manifest.delete_package("discourse", versions_to_delete)
      _(@manifest.packages).must_equal existing_packages_with_different_version

      # Reset the attribute
      @manifest.instance_variable_set(:@packages, [])
    end
  end

  describe "#write_to_s3" do
    it "checks for conflicting packages before uploading when fail_if_exists is true" do
      @manifest.codename = "stable"
      @manifest.component = "main"
      @manifest.architecture = "amd64"
      @manifest.cache_control = nil
      @manifest.fail_if_exists = true

      pkg = create_package(:name => "foo", :version => "1.0.0", :iteration => "1", :architecture => "amd64")

      Tempfile.create("package") do |tempfile|
        tempfile.write("original package data")
        tempfile.flush
        pkg.filename = tempfile.path

        @manifest.add(pkg, preserve_versions=false)
        conflict_path = pkg.url_filename(@manifest.codename)
        conflict_response = { :etag => '"different"', :metadata => {} }

        @manifest.stub :s3_exists?, ->(path) { path == conflict_path ? conflict_response : false } do
          @manifest.stub :s3_store, ->(*) { flunk("s3_store should not be called when conflict detected") } do
            _ {
              @manifest.write_to_s3
            }.must_raise Deb::S3::Utils::AlreadyExistsError
          end
        end
      end
    end
  end
end
